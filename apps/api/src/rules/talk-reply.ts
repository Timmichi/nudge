// Nudge's own words in a talk answer (specs/010-nudge-agent, "Talk first"): at most 400 characters, and never saying
// something was saved, sent or done, since nothing is saved until you tap the card's button. Plain functions, so the
// limits hold whatever the model writes.

export const TALK_MAX = 400;

const graphemes = new Intl.Segmenter("en", { granularity: "grapheme" });
const length = (text: string): number => [...graphemes.segment(text)].length;

// A sentence ends at . ! or ? (with any closing quote or bracket), then a space or the end; never after a title or a
// short form ("Dr. Patel", "St. Louis").
const SENTENCE_END = /(?<!\b(?:Dr|Mr|Mrs|Ms|St|Mt|Jr|Sr|vs|No))[.!?]+["'”’)]*(?=\s|$)/g;

// The reply as shown: whole up to 400 characters, else cut at the last full sentence that ends within 400 (Tim,
// 2026-12-20: working well over strict rules); null when it's empty or no full sentence fits.
export function fittedTalk(reply: string): string | null {
  const words = reply.trim();
  if (words === "") return null;
  if (length(words) <= TALK_MAX) return words;
  let cut: string | null = null;
  for (const end of words.matchAll(SENTENCE_END)) {
    const upTo = words.slice(0, end.index + end[0].length);
    if (length(upTo) > TALK_MAX) break;
    cut = upTo;
  }
  return cut;
}

// Whether the reply says something was saved, added, sent or set ("I've added…", "Saved.", "It's on your calendar"),
// or will be ("I'll remind you"). A question offering to ("Want me to save that?") and news about a friend ("Noah
// saved up for the trip") are fine.
const CLAIMS = [
  // I've added…, I saved…, I went ahead and made…
  /(?<!\b(?:should|shall|can|could|may|would|do)\s+)\bI(?:'ve| have)?\s+(?:just\s+|now\s+|already\s+|also\s+|went ahead and\s+|gone ahead and\s+)?(?:added|saved|sent|made|created|set|scheduled|booked|noted|put|written|logged|texted|messaged)\b/i,
  // I'll remind you…, I will add… ("Should I save that?" asks, and is fine)
  /\bI(?:'ll| will)\s+(?:add|save|send|make|create|set|schedule|book|note|put|remind|text|message)\b/i,
  // Saved. / Done! / All set. (a whole sentence; "Done anything with Noah lately?" asks)
  /(?:^|[.!?]\s+)(?:saved|added|done|sent|noted|all set|scheduled|booked)(?:\s+(?:it|that))?[.!]/i,
  // Added to your notes. / Saved it to your reminders.
  /\b(?:added|saved|sent|put)\s+(?:it\s+|that\s+)?(?:to|in|on) your\b/i,
  // That's saved. / Your promise is all set. / It's been added. ("They're all set to move" is news)
  /\b(?:it|that|this|your (?:promise|reminder|note|plan)s?)(?:'s| is| are| has been| have been| was| were)\s+(?:now\s+|all\s+|been\s+)?(?:saved|added|sent|scheduled|booked|noted|set|created|done)\b/i,
  // It's on your calendar.
  /\b(?:it|that|this)(?:'s| is)\s+(?:now\s+)?(?:on|in) your (?:calendar|list|notes|reminders|today|coming up)\b/i,
];

export function claimsSave(reply: string): boolean {
  const words = reply.replaceAll("’", "'");
  return CLAIMS.some((claim) => claim.test(words));
}
