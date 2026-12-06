import { useState, type FormEvent } from "react";
import { api, ApiError, setToken } from "../api.ts";

export function SignIn({ onSignedIn }: { onSignedIn: () => void }) {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const res = await api<{ token: string }>("/auth/sign-in", {
        body: { email, password, device_name: navigator.userAgent.includes("Windows") ? "Windows browser" : "Browser", platform: "web" },
      });
      setToken(res.token);
      onSignedIn();
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Could not reach the server.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="center-page">
      <form className="card" onSubmit={submit}>
        <h1 className="title">Tabula</h1>
        <p className="quiet" style={{ marginTop: 0, marginBottom: 24 }}>Sign in with your email and the password you were given.</p>
        {error && <p className="error" role="alert">{error}</p>}
        <label className="field">
          <span className="label">Email</span>
          <input className="input" type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} autoFocus />
        </label>
        <label className="field">
          <span className="label">Password</span>
          <input className="input" type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} />
        </label>
        <button className="btn primary" style={{ width: "100%" }} disabled={busy || !email || !password}>Sign in</button>
      </form>
    </div>
  );
}
