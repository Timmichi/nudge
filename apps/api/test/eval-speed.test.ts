import { describe, expect, it } from "vitest";
import { chatSpeed, timedMessage } from "../evals/speed.js";

// The chat's speed targets (specs/010-nudge-agent/evals.md, Tim 2026-12-20): a typical reply (the median of every chat
// message in a run) under 2,000 ms and the 95th percentile under 4,000 ms; the report names the 3 slowest cases.
describe("chatSpeed", () => {
  // Worked example: 20 messages of 100, 200 ... 2,000 ms. The median is halfway between the 10th and 11th (1,050); the
  // 95th percentile is the 19th of 20 (1,900). Break: the slowest taken as the 95th percentile, or a run over the
  // target passing.
  it("passes a run within both targets and names its 3 slowest cases", () => {
    const timed = Array.from({ length: 20 }, (_, i) => ({ id: `case-${String(i % 5)}`, ms: (i + 1) * 100 }));
    expect(chatSpeed(timed)).toEqual({
      ok: true,
      lines: [
        "Chat speed, 20 messages: typical reply 1,050 ms (target 2,000), 95th percentile 1,900 ms (target 4,000)",
        "Slowest: case-4 2,000 ms, case-3 1,900 ms, case-2 1,800 ms",
      ],
    });
  });

  // Break: a slow run passing, or the failure line not saying which target and by how much.
  it("fails a run over either target, saying which", () => {
    expect(chatSpeed([{ id: "a", ms: 2_340 }, { id: "b", ms: 2_340 }, { id: "c", ms: 1_000 }])).toEqual({
      ok: false,
      lines: [
        "Chat speed, 3 messages: typical reply 2,340 ms (target 2,000), 95th percentile 2,340 ms (target 4,000)",
        "Slowest: a 2,340 ms, b 2,340 ms, c 1,000 ms",
        "Too slow: typical reply 2,340 ms (target 2,000)",
      ],
    });
    const slowTail = [...Array.from({ length: 18 }, () => ({ id: "fast", ms: 900 })), { id: "slow", ms: 4_100 }, { id: "slow", ms: 5_000 }];
    expect(chatSpeed(slowTail)?.lines.slice(2)).toEqual(["Too slow: 95th percentile 4,100 ms (target 4,000)"]);
    expect(chatSpeed(slowTail)?.ok).toBe(false);
  });

  // A run of Text drafts only has no chat message to time. Break: a run with none failing, or crashing on an empty list.
  it("says nothing when no chat message was timed", () => {
    expect(chatSpeed([])).toBeNull();
  });
});

// One chat message's time, as the app waits (evals.md): a resend after a 503 is the same message, its wait before the
// resend left out, and a message whose request throws is still timed. Break: the quick 503 counted as a reply of its
// own, pulling the median down, or a timed-out message dropped from the check.
describe("timedMessage", () => {
  const after = <T>(ms: number, value: T) => new Promise<T>((resolve) => setTimeout(() => { resolve(value); }, ms));

  it("times a message and its resend after a 503 as one, without the pause", async () => {
    const times: number[] = [];
    const answers = [{ status: 503 }, { status: 200 }];
    const send = () => after(answers.length === 2 ? 20 : 60, answers.shift() ?? { status: 0 });
    expect(await timedMessage(send, times, 200)).toEqual({ status: 200 });
    // A timer can fire a millisecond or two early: about 80 ms of sending, never the 200 ms pause.
    expect([times.length, (times[0] ?? 0) >= 75, (times[0] ?? 0) < 200]).toEqual([1, true, true]);
  });

  it("times a message whose request throws, and throws", async () => {
    const times: number[] = [];
    const send = () => after(50, null).then(() => Promise.reject(new Error("timed out")));
    await expect(timedMessage(send, times, 200)).rejects.toThrow("timed out");
    expect([times.length, (times[0] ?? 0) >= 45]).toEqual([1, true]);
  });
});
