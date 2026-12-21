// Phone numbers and emails never go to the AI (nudge-rebuild-spec section 5, "What it is sent"): before a call they're
// swapped for markers ("[email 1]", "[phone 1]"), and after it the ones from your own words are put back
// (specs/007-hold-drop, "The API"; the same as specs/010-nudge-agent's tidying).

// An email, or a run of 7 to 15 digits with the usual spaces, dots, dashes, brackets and a leading +, ending in a group
// of 3 or more (so a date like 2026-12-20, or times like 9.30 - 10.45, aren't taken for a number).
const EMAIL = /[^\s@<>()[\]"',;:]+@[^\s@<>()[\]"',;:]+\.[A-Za-z]{2,}/g;
const PHONE = /\+?\(?\d[\d\s().-]{5,}\d/g;
// A marker, with the space before it, to take out.
const MARKER = / ?\[(?:email|phone) \d+\]/g;

const digits = (text: string): number => text.replace(/\D/g, "").length;
const isPhone = (run: string): boolean => digits(run) >= 7 && digits(run) <= 15 && /\d{3}$/.test(run);

export interface Masked {
  // Each text as it is sent, with markers in place of the details.
  texts: string[];
  // The markers to put back, and what each stands for: only those first seen in the texts `mask` was told to keep.
  kept: Map<string, string>;
}

// Masks every text with one set of markers, so a detail in two of them gets the same marker. Only the details first
// seen in the first `keep` texts are put back after the call.
export function mask(texts: string[], keep: number): Masked {
  const markers = new Map<string, string>();
  const kept = new Map<string, string>();
  let emails = 0;
  let phones = 0;
  const swap = (value: string, kind: "email" | "phone", index: number): string => {
    let marker = markers.get(value);
    if (marker === undefined) {
      marker = kind === "email" ? `[email ${String((emails += 1))}]` : `[phone ${String((phones += 1))}]`;
      markers.set(value, marker);
      if (index < keep) kept.set(marker, value);
    }
    return marker;
  };
  const masked = texts.map((text, index) =>
    text
      .replace(EMAIL, (email) => swap(email, "email", index))
      .replace(PHONE, (run) => (isPhone(run) ? swap(run, "phone", index) : run)),
  );
  return { texts: masked, kept };
}

// The answer with your details put back, and any other marker (one from the change, or made up) taken out; null when
// one of yours is missing, so the words can't silently lose a number or an address.
export function unmask(answer: string, kept: Map<string, string>): string | null {
  let text = answer;
  for (const [marker, value] of kept) {
    if (!text.includes(marker)) return null;
    text = text.replaceAll(marker, value);
  }
  // What's put back can't look like a marker (no brackets in either pattern), so what's left is the change's or made up.
  return text.replace(MARKER, "").trim();
}

// Whether the answer has a marker that isn't one of yours: a note's number or email, never put back, so words using it
// would read "Her number is, from your note."
export function hasOtherMarker(answer: string, kept: Map<string, string>): boolean {
  let text = answer;
  for (const marker of kept.keys()) text = text.replaceAll(marker, "");
  return text.replace(MARKER, "") !== text;
}

// A field of an answer that needn't keep every detail (one card of several): the details it has put back, any other
// marker taken out.
export function putBack(answer: string, kept: Map<string, string>): string {
  let text = answer;
  for (const [marker, value] of kept) text = text.replaceAll(marker, value);
  return text.replace(MARKER, "").trim();
}
