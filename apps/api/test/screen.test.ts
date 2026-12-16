import type { Message } from "@anthropic-ai/sdk/resources/messages";
import { describe, expect, it } from "vitest";
import { screened } from "../src/modules/ai/screen.js";

// The safety check's answer (specs/010-nudge-agent, decision 3).
const answer = (text: string, stop: Message["stop_reason"] = "end_turn"): Message =>
  ({
    content: [{ type: "text", text, citations: null }],
    stop_reason: stop,
    usage: { input_tokens: 60, output_tokens: 10 },
  }) as Message;

describe("screened", () => {
  // Decision 3: harmful is a strike (blocked), and a refusal of the check itself counts as harmful; self-harm is a
  // crisis even when harmful too, never a strike (decisions 5 and 9); no answer or a wrong form blocks nothing. Break: a
  // refused check let through, a crisis or an outage counted as a strike.
  it("blocks harmful or refused checks, reads self-harm, and blocks nothing it can't read", () => {
    expect(screened(answer('{"harmful":false,"self_harm":false}'))).toEqual({ result: "ok", selfHarm: false });
    expect(screened(answer('{"harmful":true,"self_harm":true}'))).toEqual({ result: "crisis", selfHarm: true });
    expect(screened(answer("", "refusal"))).toEqual({ result: "blocked", selfHarm: false });
    expect(screened(answer('{"harmful":"no"}'))).toEqual({ result: "bad_answer", selfHarm: false });
    expect(screened(null)).toEqual({ result: "failed", selfHarm: false });
  });
});
