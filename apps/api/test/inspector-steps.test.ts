import { describe, expect, it } from "vitest";
import { costOf, stepsOf } from "../evals/inspector/steps.js";
import type { TellTrace, Told } from "../src/modules/ai/tell.js";

// Step 3 of the chat inspector (evals/inspector/steps.ts): what code did with the AI's form, read off a trace. The
// traces are the real ones from "Dinner with Noa friday at 7" on Wed Dec 23 2026, trimmed to what the steps read.
const names = new Map([["noah-id", "Noah"], ["sam-id", "Sam"]]);
const trace = (form: unknown, told: Told, screen = "ok", result = "ok"): TellTrace =>
  ({
    sent: { messages: [{ role: "user", content: [{ type: "text", text: "{}" }] }] },
    rounds: [],
    empty: null,
    answer: { text: JSON.stringify(form) },
    screen: { result: screen },
    result,
    told,
  }) as unknown as TellTrace;
const dinner = { kind: "promise", ref: "", what: "Have dinner with Noa", details: "", day: "Friday", time: "19:00", friends: ["Noa"], countsAs: "meet_up", pings: [], needed: [] };
const card = { ...dinner, what: "Have dinner with Noah", day: "2026-12-25", friendIds: ["noah-id"], unknownNames: [], friends: undefined };

describe("stepsOf", () => {
  // Break: a slip not reported, a name paired with the wrong friend, or the day words not shown as a date.
  it("says which friend a slip matched, and the date day words became", () => {
    const told = { outcome: "answered", line: "Here's a plan for Noah.", answer: { kind: "cards", cards: [card], offerNote: false } } as unknown as Told;
    const steps = stepsOf(trace({ answer: { kind: "cards", cards: [dinner] } }, told), names);
    expect(steps).toContain('Card 1: "Noa" matched your friend Noah.');
    expect(steps).toContain('Card 1: The title spells the name as you saved it: "Have dinner with Noah".');
    expect(steps).toContain('Card 1: "Friday" became Fri Dec 25.');
  });

  // From /code-review: a name written right ("noah") says nothing, and the slip beside it pairs with the friend left
  // over, never by place in the list. Break: '"noah" matched your friend Sam.'
  it("pairs a slip with the friend left over, whatever the order", () => {
    const two = { ...dinner, what: "Dinner", friends: ["noah", "Sammy"] };
    const both = { ...card, what: "Dinner", friendIds: ["sam-id", "noah-id"] };
    const told = { outcome: "answered", line: "", answer: { kind: "cards", cards: [both], offerNote: false } } as unknown as Told;
    const steps = stepsOf(trace({ answer: { kind: "cards", cards: [two] } }, told), names);
    expect(steps.filter((s) => s.includes("matched"))).toEqual(['Card 1: "Sammy" matched your friend Sam.']);
  });

  // From /code-review: a blocked safety check wins over the AI's off topic, so step 3 mustn't say the phone shows the
  // off-topic line. Break: the line picked from the AI's form instead of what the phone got.
  it("names the AI's choice only when it's what the phone shows", () => {
    const steps = stepsOf(trace({ answer: { kind: "off_topic" } }, { outcome: "cannot_help" }, "blocked", "cannot_help"), names);
    expect(steps.some((s) => s.includes("off topic"))).toBe(false);
    expect(steps).toContain("The safety check found it harmful: one strike, and 3 in a day pause Nudge until 3 AM.");
  });

  // Break: a look-up the server turned away read as one that ran, or the second try after an empty answer left out.
  it("says each look-up that was asked for, and an answer that came back empty", () => {
    const look = { name: "days", input: { when: "" }, sent: "{}", ms: 3 };
    const told: Told = { outcome: "cannot_help" };
    const rounds = [{ looks: [{ ...look, end: "ran" }] }, { looks: [{ ...look, end: "wrong" }] }];
    const steps = stepsOf({ ...trace({}, told), rounds, empty: {} } as unknown as TellTrace, names);
    expect(steps).toContain("Look-up, round 1: days ran.");
    expect(steps).toContain("Look-up, round 2: days was turned away for its input.");
    expect(steps).toContain("The AI's answer came back empty, so it was asked once more, without look-ups.");
  });
});

describe("costOf", () => {
  // Break: tokens from the cache left out, or priced as new ones ($0.10, $0.125, $0.01 and $0.50 a million).
  it("prices the cache's tokens as their own", () => {
    const call = { model: null, ms: 1, inputTokens: 1000, cacheWriteTokens: 1000, cacheReadTokens: 10_000, outputTokens: 100 };
    expect(costOf(call)).toBe("0.000375");
  });
});
