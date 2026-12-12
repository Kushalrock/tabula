import { dayOf } from "./inbound/text.ts";
import { authenticateMcpKey, mcpEnabled } from "./mcp-keys.ts";
import { mcpReport, reportNames, type ReportArgs, type ReportName } from "./mcp-reports.ts";

const versions = ["2025-11-25", "2025-06-18", "2025-03-26"];
const descriptions: Record<ReportName, string> = {
  get_overview: "Dashboard totals for free to spend, the next seven days, the current month, and attention counts.",
  get_free_to_spend: "Month-end spending allowance, daily allowance, and the amounts behind the calculation.",
  get_upcoming: "Upcoming projected payments and income, plus known overdue items. The window starts tomorrow.",
  get_month_report: "Current or historical month report and ledger spending by category. Use YYYY-MM for the month.",
  get_attention: "Unconfirmed payments, late income, overdue commitments, and cash shortfalls.",
};
const tools = reportNames.map((name) => ({
  name,
  description: descriptions[name],
  inputSchema: {
    type: "object",
    properties: name === "get_upcoming" ? { days: { type: "integer", minimum: 1, maximum: 90 } }
      : name === "get_month_report" ? { month: { type: "string", pattern: "^[1-9][0-9]{3}-(0[1-9]|1[0-2])$" } } : {},
    additionalProperties: false,
  },
  annotations: { readOnlyHint: true, openWorldHint: false },
}));
const headers = { "cache-control": "no-store" };
const isObject = (value: unknown): value is Record<string, unknown> =>
  value !== null && typeof value === "object" && !Array.isArray(value);

function parseArgs(name: ReportName, value: unknown): ReportArgs | null {
  if (value === undefined) return {};
  if (!isObject(value)) return null;
  const keys = Object.keys(value);
  if (!keys.length) return {};
  if (keys.length !== 1) return null;
  if (name === "get_upcoming" && typeof value.days === "number" && Number.isInteger(value.days) &&
      value.days >= 1 && value.days <= 90) return { days: value.days };
  if (name === "get_month_report" && typeof value.month === "string" &&
      /^[1-9][0-9]{3}-(0[1-9]|1[0-2])$/.test(value.month) &&
      value.month <= dayOf(new Date()).slice(0, 7)) return { month: value.month };
  return null;
}

export function createMcpHandler(authenticate = authenticateMcpKey, report = mcpReport) {
  return async (request: Request): Promise<Response> => {
    if (new URL(request.url).pathname !== "/mcp") return new Response(null, { status: 404, headers });
    // Native clients omit Origin. Browser clients are outside this listener's trust boundary.
    if (request.headers.has("origin")) return new Response(null, { status: 403, headers });
    const userId = await authenticate(request.headers.get("authorization"));
    if (!userId) return new Response(null, { status: 401, headers: { ...headers, "www-authenticate": "Bearer" } });
    if (request.method !== "POST") return new Response(null, { status: 405, headers: { ...headers, allow: "POST" } });

    const version = request.headers.get("mcp-protocol-version");
    if (version && !versions.includes(version)) return new Response(null, { status: 400, headers });

    const message: unknown = await request.json().catch(() => undefined);
    const id = isObject(message) && (typeof message.id === "number" || typeof message.id === "string") ? message.id : null;
    const error = (code: number, message: string, status = 200) =>
      Response.json({ jsonrpc: "2.0", id, error: { code, message } }, { status, headers });
    const result = (data: object) => Response.json({ jsonrpc: "2.0", id, result: data }, { headers });
    if (message === undefined) return error(-32700, "Invalid JSON", 400);
    if (!isObject(message) || message.jsonrpc !== "2.0" || typeof message.method !== "string") {
      return error(-32600, "Invalid request", 400);
    }
    if (id === null) {
      return !("id" in message) && message.method.startsWith("notifications/")
        ? new Response(null, { status: 202, headers }) : error(-32600, "Invalid request", 400);
    }

    switch (message.method) {
      case "initialize": {
        const requested = isObject(message.params) ? message.params.protocolVersion : undefined;
        if (typeof requested !== "string") return error(-32602, "Expected a protocol version");
        return result({
          protocolVersion: versions.includes(requested) ? requested : versions[0],
          capabilities: { tools: {} },
          serverInfo: { name: "tabula", version: "0.2.0" },
        });
      }
      case "ping":
        return result({});
      case "tools/list":
        return result({ tools });
      case "tools/call": {
        const params = message.params;
        const name = isObject(params) ? reportNames.find((name) => name === params.name) : undefined;
        if (!name || !isObject(params)) return error(-32602, "Unknown Tabula tool");
        const args = parseArgs(name, params.arguments);
        if (!args) return error(-32602, "Invalid tool arguments");
        try {
          const data = await report(userId, name, args);
          return result({
            ...(version === versions[2] ? {} : { structuredContent: data }),
            content: [{ type: "text", text: JSON.stringify(data) }],
          });
        } catch (err) {
          console.error("MCP report failed", err);
          return result({ isError: true, content: [{ type: "text", text: "Tabula could not load this report." }] });
        }
      }
      default:
        return error(-32601, "Method not found");
    }
  };
}

export function startMcp() {
  if (!mcpEnabled()) return;
  const hostname = process.env.TABULA_MCP_HOST ?? "127.0.0.1";
  const port = Number(process.env.TABULA_MCP_PORT ?? 8789);
  if (!hostname || !Number.isInteger(port) || port < 1 || port > 65535) throw new Error("Invalid MCP listener address");
  Bun.serve({ hostname, port, maxRequestBodySize: 16_384, fetch: createMcpHandler() });
  console.log(`Tabula MCP listening on ${hostname}:${port}`);
}
