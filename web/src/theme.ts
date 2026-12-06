// Theme per device: note | vault | passbook | auto (Note by day, Vault when the OS is dark).

export type ThemeChoice = "auto" | "note" | "vault" | "passbook";
const KEY = "tabula.theme";

export function getTheme(): ThemeChoice {
  try {
    const t = localStorage.getItem(KEY);
    if (t === "note" || t === "vault" || t === "passbook") return t;
  } catch { /* ignore */ }
  return "auto";
}

export function setTheme(t: ThemeChoice): void {
  try {
    localStorage.setItem(KEY, t);
  } catch { /* ignore */ }
  applyTheme();
}

const dark = window.matchMedia("(prefers-color-scheme: dark)");

export function applyTheme(): void {
  const t = getTheme();
  document.documentElement.dataset.theme = t === "auto" ? (dark.matches ? "vault" : "note") : t;
}

dark.addEventListener("change", applyTheme);
