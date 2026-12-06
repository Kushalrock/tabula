import { useState, type FormEvent } from "react";
import { api, ApiError } from "../api.ts";

export function ChangePassword({ onDone }: { onDone: () => void }) {
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [again, setAgain] = useState("");
  const [error, setError] = useState<string | null>(null);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (next !== again) return setError("The two new passwords are different.");
    try {
      await api("/auth/password", { body: { current_password: current, new_password: next } });
      onDone();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not reach the server.");
    }
  };

  return (
    <div className="center-page">
      <form className="card" onSubmit={submit}>
        <h1 className="title">Choose your password</h1>
        <p className="quiet" style={{ marginTop: 0, marginBottom: 24 }}>Replace the starting password. At least 12 characters.</p>
        {error && <p className="error" role="alert">{error}</p>}
        <label className="field">
          <span className="label">Starting password</span>
          <input className="input" type="password" autoComplete="current-password" value={current} onChange={(e) => setCurrent(e.target.value)} autoFocus />
        </label>
        <label className="field">
          <span className="label">New password</span>
          <input className="input" type="password" autoComplete="new-password" value={next} onChange={(e) => setNext(e.target.value)} />
        </label>
        <label className="field">
          <span className="label">New password again</span>
          <input className="input" type="password" autoComplete="new-password" value={again} onChange={(e) => setAgain(e.target.value)} />
        </label>
        <button className="btn primary" style={{ width: "100%" }} disabled={!current || next.length < 12}>Save password</button>
      </form>
    </div>
  );
}
