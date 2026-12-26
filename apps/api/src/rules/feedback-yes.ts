// Your yes to Nudge's offer to send a question it can't answer as feedback (specs/010-nudge-agent, "Answers about Nudge
// itself"). Code reads it, since the model sometimes took the yes for a plan (evals, 2026-12-24).
const YES = /^(?:(?:yes|yeah|yep|yup|sure|ok|okay|please do|please|go ahead|do it|send it(?: as feedback)?|👍)[,.!\s]*)+$/i;
// The whole question, so an offer with anything else in it ("…as feedback and plan dinner?") is left to the model.
const TO = String.raw`(?: to (?:the makers|the Nudge team|the Nudge makers|the people who make Nudge))?`;
const OFFER = new RegExp(String.raw`^\s*(?:(?:do you want (?:me )?to|want (?:me )?to|would you like (?:me )?to|should I|shall I) )?send (?:it|this|that|(?:the|your) question)${TO} as feedback${TO}(?: so (?:the makers|they) can (?:see|answer) it)?\?$`, "i");
const IF_SO = /\s+If (?:so|yes),? I(?:'|’)ll send (?:it|that|(?:the|your) question)(?: as it is)?\.$/i;

// The question to send, or null when the message isn't a plain yes, or feedback isn't the only thing Nudge last asked.
// Null too when it's unclear which message to send: Nudge offered before, or your last one answered a question of Nudge's.
export function feedbackYes(text: string, turns: { from: "you" | "nudge"; text: string }[]): string | null {
  const last = turns.at(-1);
  if (last?.from !== "nudge" || !YES.test(text.trim())) return null;
  const said = last.text.trim().replace(IF_SO, "");
  const asked = said.match(/[^.!?]*\?/g) ?? [];
  const [offer = ""] = asked;
  if (asked.length !== 1 || !said.endsWith("?") || !OFFER.test(offer)) return null;
  const earlier = turns.slice(0, -1).filter((turn) => turn.from === "nudge");
  if (earlier.some((turn) => /\bas feedback\b/i.test(turn.text)) || earlier.at(-1)?.text.trim().endsWith("?")) return null;
  return turns.findLast((turn) => turn.from === "you")?.text ?? null;
}
