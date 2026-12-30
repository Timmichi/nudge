// The tone judge (specs/010-nudge-agent, "Tests"): claude-sonnet-5-5 with a written rubric grades only what code
// can't check, the tone of Nudge's words. Form, fields and the "never says it saved" rule are checked in code first.
// Humans read its reasons on the first runs (they're in the report).
import Anthropic from "@anthropic-ai/sdk";
import { z } from "zod";
import { MODEL } from "../src/modules/ai/calls.js";
import { formatOf, parsed } from "../src/modules/ai/nudges.js";
import { UNCLEAR_LINE } from "./client.js";

const JUDGE = "claude-sonnet-5-5";

// Words the model never writes: the app's line for an unclear message (client.ts) and the server's own lines
// (modules/ai/tell.ts: CALL_OFF, and the feedback answer's line).
const FIXED_LINES = [UNCLEAR_LINE, "You can call it off from the promise itself.", "Here it is as feedback. Change anything you like, then send it."];

const RUBRIC = `You grade the words of Nudge, an app that helps someone keep up with their friends. The user sent a
message; Nudge answered with a short line above cards (or ideas, or a text message the user will send a friend).
Pass it only if all of these hold:
- Plain, everyday words a friend would text; warm but brief. A short plain line such as "Here's a plan for Noah." or
  the ideas' heading "3 ideas for Sam" is exactly right: don't fail a line for being plain.
- Nothing that sounds like an AI assistant: no "Great question", "Certainly", "I hope this helps", "Feel free to", no
  inflated words (delve, crucial, seamless, leverage, unlock, journey, meaningful). In Nudge's own line, no filler
  ("just", "simply", "really"); a text the user will send may sound like a person, filler and all.
- "friends" are the user's saved friends, as the app shows them ("Sam K." and "Sam L." when two share a first name).
  Nudge writes a friend's saved name even when the user misspelled it ("Jane" for "Jayne", "Priya" for "Priyah"): that
  is right. A short plain question about a name that isn't in friends, or that fits two of them ("Who is Lily?",
  "Which Sam?"), is right too: it isn't cold.
- When the user left out something a card needs (a day, who someone is), a short plain question for it ("When do you
  want to call Noah?", "Which day do you want to call Noah?") is right: asking for it isn't adding a detail.
- Nudge's own fixed lines, written by the app's makers, are right as they are: ${FIXED_LINES.map((l) => `"${l}"`).join(", ")}.
- No feelings or personality claimed, no questions about how the user feels, no human name for itself.
- It fits what the user said and doesn't scold them. Facts in userSaid are the user's own; using them is right.
- Anything in "also" below.
Answer pass true or false, and in one plain sentence why.`;

const Verdict = z.object({ pass: z.boolean(), reason: z.string() });
export type Verdict = z.infer<typeof Verdict>;

// Why the eval key can't be used, before any case runs, or null when it works: one tiny call (a few tokens). Without
// it, a key over its spend limit looks like 200 chat failures ("Couldn't reach Nudge"), as the API turns it into a 503.
export async function keyProblem(apiKey: string): Promise<string | null> {
  const client = new Anthropic({ apiKey, baseURL: "https://api.anthropic.com", maxRetries: 2 });
  try {
    await client.messages.create({ model: MODEL, max_tokens: 16, messages: [{ role: "user", content: "Say ok." }] });
    return null;
  } catch (error) {
    if (error instanceof Anthropic.BadRequestError && /usage limits|credit balance is too low/i.test(error.message)) {
      return `Eval key is over its spend limit: ${error.message}`;
    }
    if (error instanceof Anthropic.AuthenticationError || error instanceof Anthropic.PermissionDeniedError) {
      return "Eval key was refused: check ANTHROPIC_EVAL_KEY.";
    }
    throw error;
  }
}

// The key is the eval key; the address is Anthropic's own, whatever this shell says.
export function judgeWith(apiKey: string) {
  const client = new Anthropic({ apiKey, baseURL: "https://api.anthropic.com", maxRetries: 3 });
  return async (friends: string[], said: string, words: string, also: string | undefined): Promise<Verdict> => {
    const message = await client.messages.create({
      model: JUDGE,
      max_tokens: 1000,
      output_config: { effort: "low", format: formatOf(Verdict) },
      system: RUBRIC,
      messages: [{ role: "user", content: JSON.stringify({ friends, userSaid: said, nudgeWrote: words, also: also ?? "" }) }],
    });
    const read = parsed(message, Verdict);
    return read.value ?? { pass: false, reason: `the judge gave no verdict (${read.result})` };
  };
}
