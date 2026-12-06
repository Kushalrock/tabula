import type { ReactNode } from "react";
import { Link, useLocation } from "wouter";
import { getTheme, setTheme, type ThemeChoice } from "./theme.ts";
import { usePending } from "./screens/Confirm.tsx";
import { EntryEditorHost } from "./EntryEditor.tsx";
import { ChatBubble } from "./Assistant.tsx";
import { TourHost, openTour } from "./Tour.tsx";
import { useSettings } from "./store.ts";

const NAV: { href: string; label: string }[] = [
  { href: "/", label: "Home" },
  { href: "/ledger", label: "Ledger" },
  { href: "/lineup", label: "Lineup" },
  { href: "/confirm", label: "To confirm" },
  { href: "/statement", label: "Statement" },
  { href: "/insights", label: "Insights" },
  { href: "/stand", label: "Where you stand" },
  { href: "/coming", label: "Coming up" },
  { href: "/trips", label: "Trips" },
  { href: "/friends", label: "Friends" },
  { href: "/accounts", label: "Accounts" },
  { href: "/settings", label: "Settings" },
];

/** Splits mode (trips and friends only) keeps the rail short. */
const SPLITS_NAV = new Set(["/", "/trips", "/friends", "/ledger", "/settings"]);

const THEMES: ThemeChoice[] = ["auto", "note", "vault", "passbook"];

export function Shell({ children, email, onSignOut }: { children: ReactNode; email: string; onSignOut: () => void }) {
  const [loc] = useLocation();
  const pending = usePending().length;
  const splits = useSettings()?.mode === "splits";
  const nav = splits ? NAV.filter((n) => SPLITS_NAV.has(n.href)) : NAV;
  const cycleTheme = () => {
    const i = THEMES.indexOf(getTheme());
    setTheme(THEMES[(i + 1) % THEMES.length]!);
  };
  return (
    <div className="shell">
      <nav className="rail" aria-label="Main">
        <Link href="/" className="brand">Tabula</Link>
        {nav.map((n) => (
            <Link key={n.href} href={n.href} className="nav" aria-current={loc === n.href || (n.href !== "/" && loc.startsWith(n.href)) ? "page" : undefined}>
              {n.label}
              {n.href === "/confirm" && pending > 0 && <span className="mono" style={{ marginLeft: "auto", fontSize: 12 }}>{pending}</span>}
            </Link>
        ))}
        <div className="foot">
          <button className="btn small" onClick={() => openTour()}>How Tabula works</button>
          <button className="btn small" onClick={cycleTheme}>Theme</button>
          <button className="btn small" onClick={onSignOut} title={`Signed in as ${email}`}>Sign out</button>
        </div>
      </nav>
      <main className="desk">{children}</main>
      <EntryEditorHost />
      <TourHost />
      <ChatBubble />
    </div>
  );
}
