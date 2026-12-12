# Tabula MCP

Tabula MCP exposes read-only finance summaries from a self-hosted Tabula server. It is off by default and runs on a separate listener. The normal website port never serves the MCP endpoint.

## Enable and connect

1. Set `TABULA_MCP_ENABLED=true` on the Tabula server and restart it. On a native install, the default listener is `127.0.0.1:8789`. In Docker Compose, uncomment the MCP port mapping under the server’s commented ports block to make it reachable on host loopback.
2. For another device on your LAN, configure an HTTPS reverse proxy on a private LAN address to forward `/mcp` to this listener. For access away from home, use a private Tailnet HTTPS endpoint forwarding to the listener. Keep the proxy off public ingress and avoid Tailscale Funnel. Loopback HTTP is suitable for a client running on the same host.
3. In the Tabula website, open **Settings → MCP access → Create access key**. Name it for the client and copy the key when it appears. You can see last-use dates and revoke keys in the same panel. The account must already have replaced its starting password.

   Server operators can also manage keys through the CLI.

   ```sh
   docker compose exec server tabula mcp create-key you@example.com "Life dashboard"
   docker compose exec server tabula mcp list-keys you@example.com
   docker compose exec server tabula mcp revoke-key you@example.com KEY_ID
   ```

   For a native development server, use `bun run --cwd server cli mcp` in place of `docker compose exec server tabula mcp`.

4. In a native MCP client, configure Streamable HTTP at `https://your-private-host/mcp` with `Authorization: Bearer YOUR_KEY`. Store the key in the client's secret settings. The service supports the handshake-based MCP revisions from 2025-03-26 through 2025-11-25. A dashboard should call MCP from its backend so the key stays out of the browser.

Keys are summary-only, bound to one Tabula user, and shown once. Tabula stores the key hash and lists its label, creation date and last use. Create individual keys for your dashboard and assistant so you can revoke them independently. An operator password reset revokes all MCP keys for that account. Responses can contain exact financial totals. Consider where a client sends or stores the reports it receives.

## Reports

| Tool | Arguments | Result |
| --- | --- | --- |
| `get_overview` | None | Free to spend, seven-day income and outgoing totals, month totals, and counts by attention type |
| `get_free_to_spend` | None | Free to spend, daily amount, month end, set-asides, and excluded income |
| `get_upcoming` | Optional `days` (1–90, default 7) | The projection from tomorrow through the specified date, with overdue income and known overdue commitments listed separately |
| `get_month_report` | Optional `month` (YYYY-MM, default current month) | Tabula's month report and ledger spending by category. Category totals measure ledger spending and are distinct from the accrued Gone total. |
| `get_attention` | None | Pending payment counts and dates, late income, overdue commitments, and balance warnings with links to Tabula |

Read the report object from the tool result's `structuredContent` or parse the JSON text fallback. The envelope includes `schema_version`, `source`, `status`, `as_of` and `calculated_at`. Successful finance reports use integer minor units in the returned `currency`. Resolve `tabula_path` against your usual Tabula website address. Overview amounts already use the same report definitions as the detailed tools. Upcoming payments can already be accounted for in Free to spend.

A `setup_required` or `splits_only` report carries no finance figures. If a refresh fails, a dashboard can show its previous reading as stale with the original `calculated_at`. Calculation time refers to the server's view of the ledger. Unsynced phone changes appear after sync. Historical monthly reports read the current ledger for that month.

Summary keys expose report figures, dates, types and category names. They omit merchant, note, account and friend labels, raw bank messages, receipts, and transaction records. MCP has no ledger write tools. Phone-only mode has no MCP server.

See the [Streamable HTTP specification](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports) for the request format.
