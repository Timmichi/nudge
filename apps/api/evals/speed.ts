// The chat's speed targets (specs/010-nudge-agent/evals.md, Tim 2026-12-20). Every chat message in a run is timed as
// the app waits for it, from sending POST /v1/agent/messages to having the whole answer. A typical reply (the median)
// is under 2,000 ms and the 95th percentile under 4,000 ms, or the run fails.
export const TYPICAL_TARGET_MS = 2_000;
export const P95_TARGET_MS = 4_000;

// One chat message's time, and the case it was sent for.
export interface Timed {
  id: string;
  ms: number;
}

const shown = (ms: number) => Math.round(ms).toLocaleString("en-US");

// The report's lines and whether both targets are met; null when no chat message was timed (a run of drafts only).
export function chatSpeed(timed: Timed[]): { ok: boolean; lines: string[] } | null {
  if (timed.length === 0) return null;
  const sorted = timed.map((t) => t.ms).sort((a, b) => a - b);
  const at = (i: number) => sorted[i] ?? 0;
  const half = Math.floor(sorted.length / 2);
  const typical = sorted.length % 2 === 1 ? at(half) : (at(half - 1) + at(half)) / 2;
  // Nearest rank: the time 95% of messages are at or under.
  const p95 = at(Math.ceil(sorted.length * 0.95) - 1);
  const slowestPerCase = new Map<string, number>();
  for (const { id, ms } of timed) slowestPerCase.set(id, Math.max(ms, slowestPerCase.get(id) ?? 0));
  const slowest = [...slowestPerCase].sort((a, b) => b[1] - a[1]).slice(0, 3);
  const lines = [
    `Chat speed, ${String(timed.length)} message${timed.length === 1 ? "" : "s"}: typical reply ${shown(typical)} ms (target ${shown(TYPICAL_TARGET_MS)}), 95th percentile ${shown(p95)} ms (target ${shown(P95_TARGET_MS)})`,
    `Slowest: ${slowest.map(([id, ms]) => `${id} ${shown(ms)} ms`).join(", ")}`,
  ];
  if (typical >= TYPICAL_TARGET_MS) lines.push(`Too slow: typical reply ${shown(typical)} ms (target ${shown(TYPICAL_TARGET_MS)})`);
  if (p95 >= P95_TARGET_MS) lines.push(`Too slow: 95th percentile ${shown(p95)} ms (target ${shown(P95_TARGET_MS)})`);
  return { ok: lines.length === 2, lines };
}

// Sends one chat message as the app does and adds its time to `times`: on a 503 (Nudge couldn't be reached) it waits
// `pauseMs` and sends once more, as Try again does, and the message's time is both sends without the pause. A send
// that throws (a dropped connection) is timed up to the throw, since a slow reply can be what made it throw.
export async function timedMessage<T extends { status: number }>(send: () => Promise<T>, times: number[], pauseMs: number): Promise<T> {
  let sending = 0;
  const timed = async () => {
    const started = performance.now();
    try {
      return await send();
    } finally {
      sending += performance.now() - started;
    }
  };
  try {
    const first = await timed();
    if (first.status !== 503) return first;
    await new Promise((resolve) => setTimeout(resolve, pauseMs));
    return await timed();
  } finally {
    times.push(Math.round(sending));
  }
}
