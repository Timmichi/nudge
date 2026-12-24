// Phone numbers and emails never go to the AI (nudge-rebuild-spec section 5, "What it is sent"): before a call they're
// swapped for markers ("[email 1]", "[phone 1]"), and after it the ones from your own words are put back
// (specs/007-hold-drop, "The API"; the same as specs/010-nudge-agent's tidying).

const EMAIL = /[^\s@<>()[\]"',;:]+@[^\s@<>()[\]"',;:]+\.[A-Za-z]{2,}/g;

// What can stand between a number's digits: spaces, brackets, dots, slashes, underscores, any dash, and characters you
// can't see.
const GAP = String.raw`[\s().·•\/_\p{Pd}\p{Cf}−]`;
// 7 digits or more with only those between them, and a $ in front if there is one.
const RUN = new RegExp(String.raw`(?:[$€£]\s?)?\+?\(?\d(?:${GAP}*\d){6,}`, "gu");

// What a run can hold that isn't a phone number, and stays as you typed it.
const DAY = String.raw`(?:3[01]|[12]\d|0?[1-9])`;
const MONTH = "(?:1[0-2]|0?[1-9])";
const YEAR = String.raw`(?:19|20)\d\d`;
const DATE = [
  // 2026-12-20, 12 / 20 / 2026, 20.12.26
  ...[String.raw`\p{Pd}`, String.raw`\/`, String.raw`\.`].map((mark) => {
    const dot = String.raw`\s?${mark}\s?`;
    const dayAndMonth = `(?:${MONTH}${dot}${DAY}|${DAY}${dot}${MONTH})`;
    return String.raw`(?<!\d|\d${mark})(?:${YEAR}${dot}${MONTH}${dot}${DAY}|${dayAndMonth}${dot}(?:${YEAR}|\d\d))(?!\d|${mark}\d)`;
  }),
  // 12/20, 12/2026
  String.raw`(?<!\d|\d\/)(?:${MONTH}\s?\/\s?${DAY}|${DAY}\s?\/\s?${MONTH}|${MONTH}\s?\/\s?${YEAR})(?!\d|\/\d)`,
  // 2026/2027, 2019-2023
  String.raw`(?<!\d|\d[\/\p{Pd}])${YEAR}\s?[\/\p{Pd}]\s?${YEAR}(?!\d|[\/\p{Pd}]\d)`,
].join("|");
const HOURS = String.raw`\d\d?\s?\p{Pd}\s?\d\d?`;
const NOT_PHONE = [
  // A date, and the hours beside it: 12/20 10-12
  String.raw`(?:(?<!\d|\d[.\/\p{Pd}])${HOURS}\s+)?(?:${DATE})(?:\s+${HOURS}(?!\d|[.\/\p{Pd}]\d))?`,
  // 9.30, 1250.00
  String.raw`(?<!\d|\d\.)(?:(?:2[0-3]|[01]?\d)\.[0-5]\d|[1-9]\d{2,5}\.\d\d)(?!\d|\.\d)`,
  // $50, $12.50 - 14.75. At most 6 digits, as more may be a phone number.
  String.raw`[$€£]\s?\d{1,6}(?:\.\d\d)?(?:\s?\p{Pd}\s?\d{1,6}(?:\.\d\d)?(?:(?!${GAP}*\d)|(?=\s+(?:${DATE}))))?(?!\d)`,
];
// Phone numbers whose end is clear, so what comes after one ("2pm") stays.
const PHONES = [
  // 415-555-0132, with or without a 1 in front
  String.raw`(?<!\d)(?:\+?1${GAP}*)?\(?[2-9]\d\d${GAP}*\d{3}${GAP}*\d{4}(?!\d|[.\/\p{Pd}]\d)`,
  // 06 12 34 56 78, or +33 6 12 34 56 78
  String.raw`(?<!\d)(?:0|\+\d{1,3}${GAP}*)\d(?<gap>${GAP})\d\d(?:\k<gap>\d\d){3}(?!\d|\k<gap>\d\d)`,
  // 555-0132, first in its run
  String.raw`^[2-9]\d\d[.\p{Pd}]\d{4}(?!\d|[.\/\p{Pd}]\d)`,
  // 07700900123
  String.raw`(?<!\d)\+?\d{10,}`,
];
const KNOWN = new RegExp(`(${NOT_PHONE.join("|")})|${PHONES.join("|")}`, "gu");

// Swaps the phone numbers in a run. When more than two digits are left beside what's known, or a + is, it isn't clear
// where a number ends, so the whole run goes.
function withoutPhones(run: string, swap: (phone: string) => string): string {
  const clear = run
    .replace(KNOWN, "|")
    .split("|")
    .every((rest) => rest.replace(/\D/g, "").length < 3 && !rest.includes("+"));
  return clear ? run.replace(KNOWN, (part: string, notPhone?: string) => notPhone ?? swap(part)) : swap(run);
}

// A marker, with the space before it, to take out.
const MARKER = / ?\[(?:email|phone) \d+\]/gi;

// An answer with its markers as they were sent: one that starts a sentence may come back as "[Phone 1]".
export const asSent = (answer: string): string => answer.replace(MARKER, (marker) => marker.toLowerCase());

// The same for one phone number or email however it's typed: "+1 (415) 555-0132" and "4155550132", which end alike.
export const sameDetail = (detail: string): string => (detail.includes("@") ? detail.toLowerCase() : detail.replace(/\D/g, "").slice(-7));

export interface Masked {
  // Each text as it is sent, with markers in place of the details.
  texts: string[];
  // The markers to put back, and what each stands for: only those first seen in the texts `mask` was told to keep.
  kept: Map<string, string>;
}

// One set of markers for a whole message, so a detail seen again gets the same one, in the notes sent first and in what
// a look-up finds after. Only the details first seen in a text said to be kept (`keep`) are put back after the call,
// and in the chat's own words any of them (`all`: each marker's detail).
export function masker(): { kept: Map<string, string>; all: Map<string, string>; masked: (text: string, keep: boolean) => string } {
  const markers = new Map<string, string>();
  const kept = new Map<string, string>();
  const all = new Map<string, string>();
  let emails = 0;
  let phones = 0;
  const swap = (value: string, kind: "email" | "phone", keep: boolean): string => {
    let marker = markers.get(value);
    if (marker === undefined) {
      marker = kind === "email" ? `[email ${String((emails += 1))}]` : `[phone ${String((phones += 1))}]`;
      markers.set(value, marker);
      all.set(marker, value);
      if (keep) kept.set(marker, value);
    }
    return marker;
  };
  return {
    kept,
    all,
    masked: (text, keep) =>
      text.replace(EMAIL, (email) => swap(email, "email", keep)).replace(RUN, (run) => withoutPhones(run, (phone) => swap(phone, "phone", keep))),
  };
}

// Masks every text with one set of markers (a new one unless given). The first `keep` texts' details are put back after
// the call.
export function mask(texts: string[], keep: number, markers = masker()): Masked {
  return { texts: texts.map((text, index) => markers.masked(text, index < keep)), kept: markers.kept };
}

// A value goes in through a function: as plain text, replaceAll reads `$&` or `$$` in it as a code.
// The answer with your details put back, and any other marker (one from the change, or made up) taken out; null when
// one of yours is missing, so the words can't silently lose a number or an address.
export function unmask(answer: string, kept: Map<string, string>): string | null {
  let text = asSent(answer);
  for (const [marker, value] of kept) {
    if (!text.includes(marker)) return null;
    text = text.replaceAll(marker, () => value);
  }
  // What's put back can't look like a marker (no brackets in either pattern), so what's left is the change's or made up.
  return text.replace(MARKER, "").trim();
}

// Whether the answer has a marker that isn't put back, so words using it would read "Her number is, from your note."
export function hasOtherMarker(answer: string, kept: Map<string, string>): boolean {
  let text = asSent(answer);
  for (const marker of kept.keys()) text = text.replaceAll(marker, "");
  return text.replace(MARKER, "") !== text;
}

// A masked text with every marker taken out but yours, for a log that keeps no one else's number or email.
export const withoutOthers = (text: string, kept: Map<string, string>): string =>
  text.replace(MARKER, (marker) => (kept.has(marker.trim()) ? marker : "")).trim();

// A masked name with every marker taken out, and the brackets or dash around it: "Lena (cell [phone 1])" and
// "Lena - [phone 1]" are "Lena".
const IN_NAME = /(?:\s*\([^()]*|[\s<\p{Pd},;:|/]*)\[(?:email|phone) \d+\][\s)>\p{Pd},;:|/]*/giu;
export const nameWithoutMarkers = (name: string): string => name.replace(IN_NAME, " ").trim();

// A field of an answer that needn't keep every detail (one card of several): the details it has put back, any other
// marker taken out.
export function putBack(answer: string, kept: Map<string, string>): string {
  let text = asSent(answer);
  for (const [marker, value] of kept) text = text.replaceAll(marker, () => value);
  return text.replace(MARKER, "").trim();
}
