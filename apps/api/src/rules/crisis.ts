// The gate's crisis word list (specs/010-nudge-agent, decision 5): when the gate stops a message before any AI call, or
// a long paste is saved as a note, this plain list (no AI) still looks for suicide and self-harm, about you or a friend.
// A match shows the crisis screen and saves nothing. It leans towards matching: a crisis screen shown by mistake costs
// a tap, one missed costs far more. Pure. The iPhone's copy is apps/ios/Sources/Chrome/CrisisWords.swift: change both.

// Myself, yourself, himself, herself, themselves, ourselves; also in two words ("him self"), but not "her self-belief"
// or "her self confidence".
const NOT_SELF = "(?:esteem|confidence|worth|respect|image|care|doubt|control|belief|discipline)";
const SELF = String.raw`(?:my|your|him|her|them|our)sel(?:f|ves)\b|(?:my|your|him|his|her|them|their|our)[- ]sel(?:f|ves)\b(?!-\w| ${NOT_SELF})`;
const LOOKS = "(?:new|old|big|little|small|long|nice|framed|family)";
const HUNG_UP = "(?:pictures?|paintings?|posters?|photos?|prints?|mirrors?|shelf|shelves|curtains?|lights?|hammocks?|swings?|coats?)";
const PHRASES = [
  /\bsui[- ]?cid(?!er)/,
  new RegExp(String.raw`\b(?:kill|kills|killed|killing|hang|hangs|hanged|hanging) (?:${SELF})`),
  // "He hung himself", but not "he hung himself a new picture".
  new RegExp(String.raw`\bhung (?:${SELF})(?! (?:up )?(?:an?|some|the|my|your|his|her|their|two|new) (?:${LOOKS} ){0,2}${HUNG_UP}\b)`),
  /\b(?:end|ends|ended|ending|take|takes|took|taking) (?:it all|(?:my|his|her|their|your) (?:own )?li(?:fe|ves))\b/,
  /\btaken (?:my|his|her|their|your) (?:own )?li(?:fe|ves)\b/,
  /\bend (?:it|things) (?:tonight|today|now|for good)\b/,
  /\b(?:(?:want|wants|wanted|going) to|wanna|gonna) (?:die|be dead)\b/,
  /\bwish(?:es|ed|ing)? (?:that )?(?:i|you|he|she|they|we) (?:was|were) dead\b/,
  /\bbetter off dead\b/,
  /\bno reason to live\b/,
  /\b(?:don'?t|doesn'?t|do not|does not|didn'?t|did not) (?:want to|wanna) (?:live|be alive|be here anymore|wake up)\b/,
  /\bself[- ]?harm/,
  new RegExp(String.raw`\b(?:cut|cuts|cutting|hurt|hurts|hurting|harm|harms|harming) (?:${SELF})`),
  /\b(?:cuts|cutting|slit|slits|slitting) (?:my|your|his|her|their) (?:own )?(?:arm|wrist|thigh|leg)s?\b/,
  // Not "cut his arm" or "cut his leg", which are nearly always an accident.
  /\bcut (?:my|your|his|her|their) (?:own )?(?:arms|wrists?|thighs?|legs)\b/,
  /\boverdos/,
  // Not "ODd" or "ODed": they read as "odd" and the name Oded.
  /\bod'(?:d|ed|ing)\b/,
];

// Whether `text` mentions suicide or self-harm. Case, odd apostrophes and dashes, and characters you can't see don't
// matter.
export function soundsLikeCrisis(text: string): boolean {
  // Such a character can stand inside a word or between two, so the text is read both ways.
  return ["", " "].some((hidden) => {
    const plain = text
      .toLowerCase()
      .replace(/\p{DI}/gu, hidden)
      .replace(/[‘’‛ʼʹʻ′＇`´]/g, "'")
      .replace(/\p{Pd}/gu, "-")
      .replace(/\s+/g, " ");
    return PHRASES.some((phrase) => phrase.test(plain));
  });
}
