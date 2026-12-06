// Optional assistant: a small chat bubble (when switched on) and its settings. Calls go through the
// server with the user's own OpenRouter key.

import { useEffect, useRef, useState } from "react";
import { api, ApiError } from "./api.ts";
import { store, useSettings } from "./store.ts";
import { Field } from "./ui.tsx";

export function ChatBubble() {
  const s = useSettings();
  const [open, setOpen] = useState(false);
  const [msgs, setMsgs] = useState<{ role: "user" | "assistant"; content: string }[]>([]);
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);
  /** Level for this chat only; starts at the saved level. */
  const [scope, setScope] = useState<string | null>(null);
  const end = useRef<HTMLDivElement>(null);
  useEffect(() => end.current?.scrollIntoView({ block: "end" }), [msgs]);
  if (!s?.assistant_on || s.assistant_bubble === false) return null;
  const level = scope ?? s.assistant_scope ?? "totals";

  const send = async () => {
    if (!text.trim() || busy) return;
    const next = [...msgs, { role: "user" as const, content: text.trim() }];
    setMsgs(next);
    setText("");
    setBusy(true);
    try {
      const r = await api<{ reply: string }>("/assistant/chat", { body: { messages: next, scope: level } });
      setMsgs([...next, { role: "assistant", content: r.reply }]);
    } catch (e) {
      setMsgs([...next, { role: "assistant", content: e instanceof ApiError ? e.message : "Could not reach the assistant." }]);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="chat">
      {open && (
        <div className="panel" role="dialog" aria-label="Assistant">
          <div style={{ display: "flex", gap: 8, alignItems: "center", padding: "10px 12px", borderBottom: "1px solid var(--rule)", fontSize: 13 }}>
            <span className="quiet">This chat sees</span>
            <select className="input" style={{ height: 32, padding: "0 8px" }} value={level} onChange={(e) => setScope(e.target.value)} aria-label="What this chat may see">
              <option value="totals">Totals only</option><option value="merchants">Totals and merchants</option><option value="everything">Everything</option>
            </select>
          </div>
          <div className="msgs">
            {msgs.length === 0 && <p className="quiet">Ask about your month, what's free to spend, or ask for a reminder to a late client.</p>}
            {msgs.map((m, i) => <div key={i} className={`msg${m.role === "user" ? " me" : ""}`}>{m.content}</div>)}
            {busy && <div className="msg quiet">…</div>}
            <div ref={end} />
          </div>
          <div style={{ display: "flex", gap: 8, padding: 10, borderTop: "1px solid var(--rule)" }}>
            <input className="input" style={{ flex: 1 }} value={text} onChange={(e) => setText(e.target.value)} onKeyDown={(e) => e.key === "Enter" && send()} placeholder="Ask" autoFocus />
            <button className="btn small primary" onClick={send} disabled={busy}>Send</button>
          </div>
        </div>
      )}
      <button className="bubble" aria-label={open ? "Close assistant" : "Open assistant"} onClick={() => setOpen(!open)}>{open ? "×" : "T"}</button>
    </div>
  );
}

/** Used when no model is set (the server's default). */
const DEFAULT_MODEL = "anthropic/claude-sonnet-5.5";
/** Model presets; OpenRouter ids change often, so edit freely (any name can be typed). Same list as the phone's. */
const MODEL_PRESETS: [string, string][] = [
  ["anthropic/claude-sonnet-5.5", "Claude Sonnet 5.5"],
  ["anthropic/claude-sonnet-4.5", "Claude Sonnet 4.5"],
  ["openai/gpt-4o-mini", "GPT-4o mini"],
  ["google/gemini-2.0-flash", "Gemini 2.0 Flash"],
];

export function AssistantSettings() {
  const s = useSettings()!;
  const [info, setInfo] = useState<{ available: boolean; has_key: boolean } | null>(null);
  const [key, setKey] = useState("");
  const [model, setModel] = useState(s.assistant_model ?? "");
  useEffect(() => { api<{ available: boolean; has_key: boolean }>("/assistant").then(setInfo).catch(() => {}); }, []);
  const set = (fields: Record<string, unknown>) => store.write([{ entity: "settings", record: { id: "main", ...fields } }]);
  return (
    <section className="section">
      <h2 className="serif" style={{ fontSize: 28, margin: "0 0 8px" }}>Assistant</h2>
      <div className="rows" style={{ paddingTop: 12 }}>
        <label style={{ display: "flex", gap: 8, alignItems: "center", marginBottom: 12 }}>
          <input type="checkbox" className="check" checked={Boolean(s.assistant_on)} onChange={(e) => set({ assistant_on: e.target.checked })} />
          On (off removes every AI feature; insights and Free to spend never need it)
        </label>
        {s.assistant_on && (
          <div className="form-grid">
            <Field label={info?.has_key ? "OpenRouter key (saved; paste to replace)" : "OpenRouter key"}>
              <div style={{ display: "flex", gap: 8 }}>
                <input className="input" style={{ flex: 1 }} type="password" value={key} onChange={(e) => setKey(e.target.value)} placeholder="sk-or-…" />
                <button className="btn small" onClick={async () => { const r = await api<{ has_key: boolean }>("/assistant/key", { method: "PUT", body: { key } }); setInfo((i) => i && { ...i, has_key: r.has_key }); setKey(""); }}>{key ? "Save" : "Remove"}</button>
              </div>
            </Field>
            <Field label="Model (pick one or type any OpenRouter name)">
              <input className="input" list="assistant-models" value={model} onChange={(e) => setModel(e.target.value)} onBlur={() => set({ assistant_model: model.trim() || null })} placeholder={DEFAULT_MODEL} />
              <datalist id="assistant-models">
                {MODEL_PRESETS.map(([id, label]) => <option key={id} value={id}>{label}</option>)}
              </datalist>
            </Field>
            <Field label="What it may see">
              <select className="input" value={s.assistant_scope ?? "totals"} onChange={(e) => set({ assistant_scope: e.target.value })}>
                <option value="totals">Totals only</option><option value="merchants">Totals and merchants</option><option value="everything">Everything</option>
              </select>
            </Field>
            <Field label="Chat bubble">
              <select className="input" value={s.assistant_bubble === false ? "off" : "on"} onChange={(e) => set({ assistant_bubble: e.target.value === "on" })}>
                <option value="on">Show</option><option value="off">Hide</option>
              </select>
            </Field>
          </div>
        )}
        {info && !info.available && s.assistant_on && <p className="error">The server has no SECRET_KEY, so it cannot store a key.</p>}
      </div>
    </section>
  );
}
