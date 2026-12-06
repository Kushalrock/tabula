// Hybrid logical clock: "<13-digit ms>:<4-digit counter>:<node>". Strings sort in causal order.
// Each device has a node id; the server uses "server".

export function formatHlc(ms: number, counter: number, node: string): string {
  return `${String(ms).padStart(13, "0")}:${String(counter).padStart(4, "0")}:${node}`;
}

export function parseHlc(s: string): { ms: number; counter: number; node: string } {
  const [ms, counter, node] = s.split(":");
  return { ms: Number(ms), counter: Number(counter), node: node ?? "" };
}

export class Clock {
  private ms = 0;
  private counter = 0;
  constructor(readonly node: string, private readonly wall: () => number = Date.now) {}

  /** A new timestamp for a local change. */
  now(): string {
    const w = this.wall();
    if (w > this.ms) {
      this.ms = w;
      this.counter = 0;
    } else {
      this.counter++;
    }
    return formatHlc(this.ms, this.counter, this.node);
  }

  /** Move past a timestamp seen from elsewhere. */
  receive(remote: string): void {
    const r = parseHlc(remote);
    const w = this.wall();
    const max = Math.max(w, this.ms, r.ms);
    if (max === this.ms && max === r.ms) this.counter = Math.max(this.counter, r.counter) + 1;
    else if (max === this.ms) this.counter++;
    else if (max === r.ms) this.counter = r.counter + 1;
    else this.counter = 0;
    this.ms = max;
  }
}
