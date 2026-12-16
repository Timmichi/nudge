// The gate's crisis word list (specs/010-nudge-agent, decision 5): when the gate stops a message before any AI call, or
// a long paste is saved as a note, this plain list (no AI) still looks for suicide and self-harm, about you or a friend.
// A match shows the crisis screen and saves nothing. It leans towards matching: a crisis screen shown by mistake costs
// a tap, one missed costs far more. Pure.

// Myself, yourself, himself, herself, themselves, ourselves.
const SELF = String.raw`(?:my|your|him|her|them|our)sel(?:f|ves)`;
const PHRASES = [
  /\bsuicid/,
  new RegExp(String.raw`\b(?:kill|kills|killed|killing|hang|hangs|hanged|hanging) ${SELF}\b`),
  /\b(?:end|ends|ended|ending|take|takes|took|taking) (?:it all|(?:my|his|her|their|your) (?:own )?li(?:fe|ves))\b/,
  /\bend (?:it|things) (?:tonight|today|now|for good)\b/,
  /\b(?:(?:want|wants|wanted|going) to|wanna|gonna) (?:die|be dead)\b/,
  /\bbetter off dead\b/,
  /\bno reason to live\b/,
  /\b(?:don'?t|doesn'?t|do not|does not|didn'?t) want to (?:live|be alive|be here anymore|wake up)\b/,
  /\bself[- ]?harm/,
  new RegExp(String.raw`\b(?:cut|cuts|cutting|hurt|hurts|hurting|harm|harms|harming) ${SELF}\b`),
  /\boverdos/,
];

// Whether `text` mentions suicide or self-harm. Case and curly apostrophes don't matter.
export function soundsLikeCrisis(text: string): boolean {
  const plain = text.toLowerCase().replace(/[‘’]/g, "'").replace(/\s+/g, " ");
  return PHRASES.some((phrase) => phrase.test(plain));
}
