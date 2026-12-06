import { useEffect, useState } from "react";
import { Route, Switch, Redirect } from "wouter";
import { api, ApiError, getToken, setToken, type Me } from "./api.ts";
import { store, useSettings } from "./store.ts";
import { SignIn } from "./screens/SignIn.tsx";
import { ChangePassword } from "./screens/ChangePassword.tsx";
import { Onboarding } from "./screens/Onboarding.tsx";
import { Overview } from "./screens/Overview.tsx";
import { Ledger } from "./screens/Ledger.tsx";
import { Accounts } from "./screens/Accounts.tsx";
import { Settings } from "./screens/Settings.tsx";
import { Confirm } from "./screens/Confirm.tsx";
import { Friends } from "./screens/Friends.tsx";
import { TripDetail, Trips } from "./screens/Trips.tsx";
import { Coming } from "./screens/Coming.tsx";
import { Statement } from "./screens/Statement.tsx";
import { Insights } from "./screens/Insights.tsx";
import { Lineup } from "./screens/Lineup.tsx";
import { Stand } from "./screens/Stand.tsx";
import { Shell } from "./Shell.tsx";
import { SyncPage } from "./screens/SyncPage.tsx";

type Session = { state: "loading" } | { state: "out" } | { state: "in"; me: Me };

/** Sync links (https://<host>/s#<payload>) open a public page: no sign-in, no API call. */
const isSyncLink = () => /^\/s\/?$/.test(window.location.pathname);

export function App() {
  if (isSyncLink()) return <SyncPage />;
  return <Signed />;
}

function Signed() {
  const [session, setSession] = useState<Session>({ state: getToken() ? "loading" : "out" });

  const load = async () => {
    try {
      const me = await api<Me>("/auth/me");
      if (!me.must_change_password) await store.pull();
      setSession({ state: "in", me });
    } catch (e) {
      if (e instanceof ApiError && e.status === 401) setToken(null);
      setSession({ state: "out" });
    }
  };

  useEffect(() => {
    if (getToken()) void load();
  }, []);

  // Pick up changes from the phone when the tab comes back.
  useEffect(() => {
    const onFocus = () => session.state === "in" && store.ready && void store.pull();
    window.addEventListener("focus", onFocus);
    return () => window.removeEventListener("focus", onFocus);
  }, [session.state]);

  const signOut = async () => {
    await api("/auth/sign-out", { method: "POST" }).catch(() => {});
    setToken(null);
    store.reset();
    setSession({ state: "out" });
  };

  if (session.state === "loading") return null;
  if (session.state === "out") return <SignIn onSignedIn={load} />;
  if (session.state === "in" && session.me.must_change_password) return <ChangePassword onDone={load} />;
  return <Desk email={session.me.email} onSignOut={signOut} />;
}

function Desk({ email, onSignOut }: { email: string; onSignOut: () => void }) {
  const settings = useSettings();
  if (!settings?.onboarded) return <Onboarding />;
  return (
    <Shell email={email} onSignOut={onSignOut}>
      <Switch>
        <Route path="/" component={Overview} />
        <Route path="/ledger" component={Ledger} />
        <Route path="/accounts" component={Accounts} />
        <Route path="/settings" component={Settings} />
        <Route path="/confirm" component={Confirm} />
        <Route path="/friends" component={Friends} />
        <Route path="/trips" component={Trips} />
        <Route path="/trips/:id" component={TripDetail} />
        <Route path="/lineup" component={Lineup} />
        <Route path="/coming" component={Coming} />
        <Route path="/plan"><Redirect to="/coming" /></Route>
        <Route path="/statement" component={Statement} />
        <Route path="/insights" component={Insights} />
        <Route path="/stand" component={Stand} />
        <Route>
          <Redirect to="/" />
        </Route>
      </Switch>
    </Shell>
  );
}
