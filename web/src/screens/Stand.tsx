// Where you stand: a quiet, estimated net position (shared/src/position.ts). Not the app's focus; every line
// says when it was last right, and the whole is only as fresh as its oldest part.

import { useMemo, useState } from "react";
import type { Investment, Owed } from "@tabula/schema";
import { localToday, position, type PositionLine } from "@tabula/shared";
import { Link } from "wouter";
import { store, useAll, useSettings } from "../store.ts";
import { shortDate, useMoney } from "../format.ts";
import { Section } from "../ui.tsx";
import { useFreeData } from "../plan.ts";
import { OwedForm, WorthForm } from "./Lineup.tsx";

export function Stand() {
  const settings = useSettings()!;
  const fd = useFreeData();
  const people = useAll("person");
  const money = useMoney();
  const today = localToday();
  const [worth, setWorth] = useState<Investment | null>(null);
  const [owed, setOwed] = useState<Owed | null>(null);
  const pos = useMemo(() => (fd ? position({ ...fd, people }, today) : null), [fd, people, today]);
  if (!pos) return null;
  const base = settings.base_currency;
  const f = (v: number) => money(v, base, { minor: "never" });
  const oldest = [...pos.have, ...pos.owe].filter((l) => l.asOf === pos.asOf && l.asOf < today)[0];

  const open = (l: PositionLine) => {
    if (l.kind === "investment") setWorth(store.get("investment", l.id) ?? null);
    if (l.kind === "owed") setOwed(store.get("owed", l.id) ?? null);
  };
  const row = (l: PositionLine) => {
    const clickable = l.kind === "investment" || l.kind === "owed";
    const where = l.kind === "friend" ? "/friends" : l.kind === "account" || l.kind === "card" ? "/accounts" : null;
    const body = (
      <>
        <div>
          <div className="name">{l.name}</div>
          <div className="meta">{l.asOf === today ? "up to date" : `updated ${shortDate(l.asOf)}`}{clickable ? (l.kind === "investment" ? " · tap to update worth" : " · tap to update what's left") : ""}</div>
        </div>
        <span className="amt">{f(l.amount)}</span>
      </>
    );
    if (clickable) {
      return (
        <div key={`${l.kind}${l.id}`} className="row" role="button" tabIndex={0} style={{ gridTemplateColumns: "1fr auto", cursor: "pointer" }}
          onClick={() => open(l)} onKeyDown={(e) => e.key === "Enter" && open(l)}>{body}</div>
      );
    }
    return where
      ? <Link key={`${l.kind}${l.id}`} href={where} className="row" style={{ gridTemplateColumns: "1fr auto", textDecoration: "none", color: "var(--ink)" }}>{body}</Link>
      : <div key={`${l.kind}${l.id}`} className="row" style={{ gridTemplateColumns: "1fr auto" }}>{body}</div>;
  };

  return (
    <>
      <h1 className="title">Where you stand</h1>
      <p className="sentence" style={{ marginBottom: 6 }}>
        Net <span className="mono">{f(pos.net)}</span>
      </p>
      <p className="quiet" style={{ marginTop: 0 }}>
        Estimated · as of {shortDate(pos.asOf)}
        {oldest ? <>. Oldest part: {oldest.name}, last updated {shortDate(oldest.asOf)}; tap it below to refresh.</> : "."}
      </p>
      <div className="grid2">
        <Section title="You have" action={<span className="mono quiet">{f(pos.haveTotal)}</span>}>
          {pos.have.length ? pos.have.map(row) : <p className="quiet" style={{ padding: "12px 0" }}>Nothing yet.</p>}
        </Section>
        <Section title="You owe" action={<span className="mono quiet">{f(pos.oweTotal)}</span>}>
          {pos.owe.length ? pos.owe.map(row) : <p className="quiet" style={{ padding: "12px 0" }}>Nothing.</p>}
        </Section>
      </div>
      {worth && <WorthForm item={worth} onDone={() => setWorth(null)} />}
      {owed && <OwedForm item={owed} onDone={() => setOwed(null)} />}
    </>
  );
}
