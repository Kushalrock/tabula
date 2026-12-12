import { useEffect, useState } from "react";
import { api } from "./api.ts";

type KeyInfo = { id: string; label: string; created_at: string; last_used_at: string | null };
type KeyList = { enabled: boolean; keys: KeyInfo[] };
const errorMessage = (error: unknown) => error instanceof Error ? error.message : "Something went wrong.";
const displayDate = (date: string) => new Date(date).toLocaleString();

export function McpSettings() {
  const [data, setData] = useState<KeyList>();
  const [label, setLabel] = useState("");
  const [secret, setSecret] = useState("");
  const [copied, setCopied] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;
    api<KeyList>("/mcp/keys").then(
      (result) => { if (active) setData(result); },
      (error) => { if (active) setError(errorMessage(error)); },
    );
    return () => { active = false; };
  }, []);

  async function create() {
    setError("");
    setBusy(true);
    try {
      const { key, token } = await api<{ key: KeyInfo; token: string }>("/mcp/keys", { body: { label: label.trim() } });
      setData((current) => current && { ...current, keys: [...current.keys, key] });
      setLabel("");
      setCopied(false);
      setSecret(token);
    } catch (error) {
      setError(errorMessage(error));
    } finally {
      setBusy(false);
    }
  }

  async function revoke(key: KeyInfo) {
    if (!window.confirm(`Revoke “${key.label}”? Its client will lose access immediately.`)) return;
    setError("");
    setBusy(true);
    try {
      await api("/mcp/keys/" + encodeURIComponent(key.id), { method: "DELETE" });
      setData((current) => current && { ...current, keys: current.keys.filter((item) => item.id !== key.id) });
    } catch (error) {
      setError(errorMessage(error));
    } finally {
      setBusy(false);
    }
  }

  async function copy() {
    try {
      await navigator.clipboard.writeText(secret);
      setCopied(true);
      setError("");
    } catch {
      setError("Select the access key and copy it manually.");
    }
  }

  return (
    <section className="section">
      <h2 className="serif" style={{ fontSize: 28, margin: "0 0 8px" }}>MCP access</h2>
      <div className="rows" style={{ paddingTop: 12 }}>
        <p className="quiet">Give a dashboard or assistant read-only access to your financial summaries.</p>
        {error && <p role="alert">{error}</p>}
        {!data && !error && <p role="status">Loading access keys…</p>}
        {data && !data.enabled && <p>MCP is off. Enable it on your Tabula server to create a key.</p>}
        {data?.enabled && !secret && (
          <form onSubmit={(event) => { event.preventDefault(); void create(); }}>
            <label className="field">
              <span className="label">Key name</span>
              <input className="input" value={label} onChange={(event) => setLabel(event.target.value)}
                placeholder="Life dashboard" required maxLength={100} disabled={busy} />
            </label>
            <button type="submit" className="btn small" disabled={busy || !label.trim()}>Create access key</button>
          </form>
        )}
        {secret && (
          <div>
            <label className="field">
              <span className="label">Access key · shown once</span>
              <input className="input mono" value={secret} readOnly onFocus={(event) => event.target.select()} />
            </label>
            <button className="btn small" onClick={() => void copy()}>{copied ? "Copied" : "Copy key"}</button>{" "}
            <button className="btn small" onClick={() => { setSecret(""); setError(""); }}>Done</button>
          </div>
        )}
        {data?.keys.map((key) => (
          <div key={key.id} className="row">
            <div>
              <strong>{key.label}</strong>
              <div className="quiet">Created {displayDate(key.created_at)} · {key.last_used_at ? "Last used " + displayDate(key.last_used_at) : "Never used"}</div>
            </div>
            <button className="btn small" disabled={busy || !!secret} onClick={() => void revoke(key)}>Revoke</button>
          </div>
        ))}
      </div>
    </section>
  );
}
