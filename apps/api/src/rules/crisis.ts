// The gate's crisis word list (specs/010-nudge-agent, decision 5): when the gate stops a message before any AI call, or
// a long paste is saved as a note, this plain list (no AI) still looks for suicide and self-harm, about you or a friend.
// A match shows the crisis screen and saves nothing. It leans towards matching: a crisis screen shown by mistake costs
// a tap, one missed costs far more. Pure.

const PHRASES = [
  /\bsuicid/,
  /\bkill(?:ing)? (?:my|him|her|them)sel(?:f|ves)\b/,
  /\b(?:end|ended|ending|take|took|taking) (?:it all|(?:my|his|her|their|your) (?:own )?li(?:fe|ves))\b/,
  /\bend (?:it|things) (?:tonight|today|now|for good)\b/,
  /\b(?:want|wants|wanna|going|gonna) to die\b/,
  /\bwant to be dead\b/,
  /\bbetter off dead\b/,
  /\bno reason to live\b/,
  /\bdon'?t want to (?:live|be alive|be here anymore|wake up)\b/,
  /\bself[- ]?harm/,
  /\b(?:cut|cutting|hurt|hurting|harm|harming) (?:my|him|her|them)sel(?:f|ves)\b/,
  /\boverdos/,
];

// Whether `text` mentions suicide or self-harm. Case and curly apostrophes don't matter.
export function soundsLikeCrisis(text: string): boolean {
  const plain = text.toLowerCase().replace(/[‘’]/g, "'").replace(/\s+/g, " ");
  return PHRASES.some((phrase) => phrase.test(plain));
}
