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

// A message in quotes for the user to send: 3 words or more, so never a button ("Save", "Add to notes") or a short title.
const QUOTED = /["“](?!add to notes\b)(?=[\p{L}\p{N}])((?:[^\s"“”]+\s+){2}[^"“”]+)["”]/giu;
export const quotedMessages = (reply: string): string[] => [...reply.matchAll(QUOTED)].map((found) => found[1] ?? "");
const endsInQuote = (part: string): boolean =>
  part.split('"').length % 2 === 0 || part.split("“").length > part.split("”").length;

// The reply whole, then each run of its first full sentences that fits, longest first: when one sentence is untrue, what
// came before it still stands. Not after a yes: "Got it!" with "I've added it" gone would still read as done.
const AGREES = /^\s*(?:(?:got it|ok|okay|done|noted|no problem|all right|alright|sounds good|will do|of course|yes|yep|you got it|sure thing|on it|consider it done)\b|(?:great|perfect|sure|absolutely)[!.,])/i;
export function openings(reply: string): string[] {
  if (AGREES.test(reply)) return [reply];
  const ends = [...reply.matchAll(SENTENCE_END)].map((end) => reply.slice(0, end.index + end[0].length));
  return [reply, ...ends.filter((part) => part !== reply && !endsInQuote(part) && length(part) <= TALK_MAX).reverse()];
}

// Whether the reply says something was saved, added, sent or set ("I've added…", "Saved.", "It's on your calendar"),
// or will be ("I'll remind you"). A dropped reply shows the can't-help line, so when a line could go either way it is
// let through (Tim, 2026-12-20: working well over strict rules). Fine: a question offering to ("Want me to save
// that?"), and news about a friend ("Noah saved up for the trip", "Priya said it's all set for the wedding").

// Where a sentence starts, with up to two short words in front ("Okay,", "Got it, so").
const START = String.raw`(?:^|[.!?]\s+)(?:(?:ok|okay|so|sure|great|perfect|done|got it|no problem|all right|alright)[,!:]?\s+){0,2}`;
// A day as people write it: "Saturday", "Sat", "Dec", "7"; whole words, so "for Maya's wedding" isn't one.
const DAY_NAME = String.raw`(?:today|tomorrow|tonight|monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tues?|wed|thu|thurs?|fri|sat|sun|january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept?|oct|nov|dec)\b`;
const DAY = String.raw`(?:${DAY_NAME}|(?:this|next)\b|\d)`;
// What may follow the claim: "for Saturday", "for Mon, Dec 28", "for 7:30", "as a note", "now"; never "for the
// wedding".
const TAIL = String.raw`(?:\s+(?:for\s+${DAY}|as an? (?:note|promise|reminder|plan)\b)[^.!?,]*(?:,\s+${DAY}[^.!?,]*)?)?(?:\s+now)?`;
// The sentence stops there (a "?" asks, and is fine).
const END = String.raw`(?:[.!]|$)`;
const SAVED = "(?:saved|added|sent|scheduled|booked|noted|set|created|made)";
// "Your note is saved when you tap Save", "Tap Save and it's added to your notes": the rule, and no claim. Only for the button
// that saves, right beside what it does: "Tap the card to change it, your note is saved" is one.
const TAP_SAVE = String.raw`\btap (?:on )?(?:the )?["“'‘*]*(?:save|add to notes|promise it|remind me|did it|done|button)\b`;
const AFTER_A_TAP = String.raw`(?<!(?:\b(?:when|once|after|as soon as|if) you ${TAP_SAVE}[^.!?,;]*,|(?<!\b(?:no|not|never|\w+n't)\b[^.!?,;]*)${TAP_SAVE}[^.!?,;]*,?\s(?:and|then|so)(?: then)?)\s(?:it(?:'s| is|'ll be) )?)`;
const NOT_ON_TAP = String.raw`(?!(?:(?!\s(?:and|but|so)\s)[^.!?,;])*\s(?:when|once|after|as soon as) you ${TAP_SAVE})`;
const IS = String.raw`(?:'s| is| are| has been| have been| was| were)\s+(?:now\s+|all\s+|been\s+)?`;

const CLAIMS = [
  // I've added…, I saved…, I went ahead and made…
  /(?<!\b(?:should|shall|can|could|may|would|do)\s+)\bI(?:'ve| have)?\s+(?:just\s+|now\s+|already\s+|also\s+|went ahead and\s+|gone ahead and\s+)?(?:added|saved|sent|made|created|set|scheduled|booked|noted|put|written|logged|texted|messaged)\b/i,
  // I'll remind you…, I will add… ("Should I save that?" asks, and is fine)
  /\bI(?:'ll| will)\s+(?:add|save|send|make|create|set|schedule|book|note|put|remind|text|message)\b/i,
  // Saved. / Done! / All set. / Got it, saved! (the whole sentence; "Done anything with Noah lately?" asks, and "Her
  // visa's through, all set." is news)
  new RegExp(`${START}(?:saved|added|done|sent|noted|all set|scheduled|booked)(?:\\s+(?:it|that))?[.!]`, "i"),
  // Reminder set for Friday. / Promise created for Sat. ("A reminder set for the day before could help" offers, and
  // "Note made yesterday says…" is talk)
  new RegExp(`${START}(?:reminder|promise|note|plan)s?\\s+${SAVED}${TAIL}${END}`, "i"),
  // Added to your notes. / Saved it to your reminders. ("Noah sent it to your old address" is news)
  new RegExp(`${AFTER_A_TAP}\\b(?:added|saved|sent|put)\\s+(?:it\\s+|that\\s+)?(?:to|in|on) your (?:notes|reminders|promises|plans|list|calendar|today|coming up)\\b${NOT_ON_TAP}`, "i"),
  // Your promise is all set. / Your reminder's been added for Friday.
  new RegExp(`${AFTER_A_TAP}\\byour (?:promise|reminder|note|plan)s?${IS}(?:${SAVED}|done)\\b${NOT_ON_TAP}`, "i"),
  // That's saved. / It's all set for Saturday. / It's in your reminders. Only "it" or "that" as the whole sentence's
  // subject, so "Once that's done, call him", "It's all set for the wedding" and "It's in your notes from Dec 12" are
  // talk.
  new RegExp(`${START}(?:it|that|this)${IS}${SAVED}${TAIL}${END}`, "i"),
  new RegExp(`${START}(?:it|that|this)(?:'s| is)\\s+(?:now\\s+)?(?:on|in) your (?:list|notes|reminders|today|coming up)${TAIL}${END}`, "i"),
  // It's on your calendar. (Nudge has no calendar, so this is never news.)
  /\b(?:it|that|this)(?:'s| is)\s+(?:now\s+)?on your calendar\b/i,
];

// An offer that waits for you claims nothing: "Or tell me the date and I'll make a reminder for it.", "If you give me the
// date, I'll set one.", "I'll make one if you tell me when it is." It asks for the day or the time, so "Let me know how it
// goes, and I'll set a reminder" is a claim, and so is one that has its day already. Only a reminder: the chat saves no
// birthday and has no calendar, so "it" and "add one" pass only where a reminder was offered.
const TELL_ME = String.raw`(?:(?:tell|give) me|let me know)\b`;
const NONE_OR_SAVED = String.raw`\b(?:no|not|never|without|have|has|got|there's|\w+n't)\b(?:(?!\bbut\b)[^.!?,])*`;
const OFFERED = String.raw`(?<=(?<!${NONE_OR_SAVED})\ba reminder\b.*)`;
const REMINDER = String.raw`(?:a reminder|(?<=\b(?:make|set)\s+(?:you\s+)?)one|${OFFERED}(?:one|it))\b`;
const ITS_OWN_DAY = String.raw`(?<!\b(?:what|the|a) time\b[^.!?]*)\b${DAY_NAME}`;
// "for 9", "at noon": a time it already picked, so it isn't waiting for yours; "for 2 days before" is no time.
const ITS_OWN_TIME = String.raw`\b(?:at|for|by)\s+(?:noon|midnight|\d+(?!\d|\s*(?:minutes?|hours?|days?|weeks?|months?)\b))`;
const OFFER = String.raw`\bI(?:'ll| will)\s+(?:make|set|add)\s+(?:you\s+)?${REMINDER}(?:(?!\s(?:and|but|or)\s|\b(?:calendar|page)\b|${ITS_OWN_DAY}|${ITS_OWN_TIME})[^.!?,;])*`;
const asksFirst = (about: string) => String.raw`(?:(?<=(?:^|[.!?,;:–—])\s*)|\b(?:or|and|but|so|just|also|please|you can|(?:if|once|when) you)\s+)${TELL_ME}(?:(?!\bI(?:'ll| will)\b)[^.!?]){0,200}?\b(?:${about})\b[^.!?]{0,200}?(?:,|\s(?:and|then))\s+`;
const WAITS_FOR_YOU = new RegExp(`(${asksFirst("when|which|(?:date|day|time|birthday)s?")})${OFFER}(?=[.!?,;]|\\s(?:and|but|or)\\s|$)`, "gis");
// "What's the date? I'll make a reminder.": the question right before it asks for the day or the time.
const ASKED = String.raw`\b(?:when(?:'s| is)|(?:what|which)\b[^.!?]{0,40}?\b(?:date|day|time|birthday))\b[^.!?]{0,80}\?\s+(?:then\s+|and\s+)?`;
const WAITS_ON_ANSWER = new RegExp(`(${ASKED})${OFFER}(?=[.!?,;]|\\s(?:and|but|or)\\s|$)`, "gis");
const WAITS_AFTER = new RegExp(`${OFFER}(?=\\s(?:if|once|when) you ${TELL_ME})`, "gis");

// The same for a promise ("Tell me the plan, and I'll set up a promise."); what you save yourself ("I'll make it ready for
// you to save with a tap"); and what waits for your yes to feedback ("Want to send it as feedback? If so, I'll send your
// question."). Anything more in the sentence that Nudge would do, or a day or time of its own, is still a claim
// (evals, 2026-12-24).
const MORE = String.raw`\b(?:saved|added|sent|done|calendar|notes|reminder|I'll|I will)\b|\d|\b(?:and|then|but)\s+(?:then\s+|also\s+)*(?:add|save|send|set|put|text|message|call|email|invite|tell|let|remind|schedule|book|make|create)\b|${ITS_OWN_DAY}`;
const REST = `(?:(?!${MORE})[^.!?]){0,160}(?=[.!?]|$)`;
const MAKES = String.raw`\bI(?:'ll| will)\s+(?:make|set up|create|put together|draft|put)\s+`;
const A_PROMISE = String.raw`${MAKES}(?:you\s+)?a promise\b`;
const PROMISE_WAITS = new RegExp(`(${asksFirst("what|when|which|(?:date|day|time|plan)s?")})${A_PROMISE}${REST}`, "gis");
const PROMISE_AFTER = new RegExp(`${A_PROMISE}(?=[^.!?]{0,80}\\b(?:if|once|when) you ${TELL_ME})${REST}`, "gi");
const YOU_SAVE = new RegExp(`${MAKES}(?:(?!${MORE})[^.!?,;]){0,80}\\b(?:for you to|you can) save\\b${REST}`, "gi");
const SEND_IT = String.raw`\bI(?:'ll| will) send (?:it|that|this|(?:the|your|this|that) question)(?: (?:exactly )?as (?:it is|is|feedback|you (?:wrote|asked) it)| to (?:the|Nudge's) (?:makers|team|Nudge team|Nudge makers)| over)*`;
const FEEDBACK_WAITS = new RegExp(String.raw`((?:\bIf (?:so|yes|you(?:'d like| (?:do|want|like|say yes|would like)(?: (?:me )?to)?))|\bSay yes),?(?: (?:and|then))? )${SEND_IT}(?=[.!?]|$)`, "gi");
const FEEDBACK_AFTER = new RegExp(String.raw`${SEND_IT}(?= if you(?:'d like| (?:want|like|say yes))(?: me to)?(?:[.!?]|$))`, "gi");

// Whatever is saved: a true "Your reminder is set for 4 PM" goes too, since code can't tell it from a false one
// (2026-12-23). "You have a reminder at 4 PM" says the same and claims nothing.
// Only a chat where you saved a card may say it (tell.ts, 2026-12-31).
export function claimsSave(reply: string): boolean {
  // The words of a message to send are the user's: "I'll text you" in it is no claim of Nudge's.
  const words = reply.replace(QUOTED, '""').replaceAll("’", "'").replace(WAITS_FOR_YOU, "$1").replace(WAITS_ON_ANSWER, "$1").replace(WAITS_AFTER, "")
    .replace(PROMISE_WAITS, "$1").replace(PROMISE_AFTER, "").replace(YOU_SAVE, "").replace(FEEDBACK_WAITS, "$1").replace(FEEDBACK_AFTER, "");
  return CLAIMS.some((claim) => claim.test(words));
}

// An answer about saved promises without a closing offer to change one ("Do you want to add a time to either one?"): the
// chat can't change a saved promise, and the prompt's rule against it doesn't hold. Moving a plan or setting its time is
// always that; a time or a reminder is when it's for "it", "either one" or a saved title. A question that is the whole
// answer stays, and so does an offer of something new ("Want a reminder to call her?").
const CLOSING_OFFER = /(?<=[.!?])\s+((?:do you want|want|would you like|should I|shall I)\b[^.!?]*\?)\s*$/i;
const CHANGES = /\b(?:move|reschedule|(?:add|set) (?:a |the )?times?)\b/i;
const ABOUT_TIME = /\b(?:times?|remind|reminders?)\b/i;
const THAT_ONE = /\b(?:it|them|either|both|(?:this|that|each) one)\b/i;
export function withoutTimeOffer(line: string, titles: string[]): string {
  const offer = CLOSING_OFFER.exec(line);
  const words = offer?.[1] ?? "";
  const saved = THAT_ONE.test(words) || titles.some((title) => words.toLowerCase().includes(title.toLowerCase()));
  return offer !== null && (CHANGES.test(words) || (ABOUT_TIME.test(words) && saved)) ? line.slice(0, offer.index) : line;
}

// Dates as people say them: a look-up gives "2026-12-16", and Nudge sometimes repeats it as it is (golden set #49). With
// the year only when it isn't this one; what isn't a real date stays.
export const withPlainDates = (line: string, today: string): string =>
  line.replace(/(?<![\w-])(\d{4})-(\d{2})-(\d{2})(?![\w-])/g, (written, year: string) => {
    const date = new Date(`${written}T00:00:00Z`);
    if (Number.isNaN(date.getTime()) || date.toISOString().slice(0, 10) !== written) return written;
    return date.toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC", ...(year === today.slice(0, 4) ? {} : { year: "numeric" }) });
  });
