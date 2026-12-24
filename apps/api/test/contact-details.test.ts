import { describe, expect, it } from "vitest";
import { hasOtherMarker, mask, putBack, unmask } from "../src/modules/ai/contact-details.js";
import { hiding, namesSent, nameSent } from "../src/modules/ai/nudges.js";

// Phone numbers and emails never go to the AI (specs/010-nudge-agent, decision 11), and your own come back exactly.
const sent = (text: string): string => mask([text], 1).texts[0] ?? "";

describe("mask", () => {
  // Made-up numbers (555-01xx, and France's 06 12 34 56 78), as people type them. Break: any digit of one sent.
  it.each([
    ["415-555-0132", "[phone 1]"],
    ["Call me on (415) 555-0199!", "Call me on [phone 1]!"],
    ["+1 415.555.0132", "[phone 1]"],
    ["14155550132", "[phone 1]"],
    ["555-0132", "[phone 1]"],
    ["415/555/0132", "[phone 1]"],
    ["415–555–0132", "[phone 1]"],
    ["415‑555−0132", "[phone 1]"],
    ["415\u{a0}555\u{202f}0132", "[phone 1]"],
    ["415\u{200b}-555-\u{2060}0132", "[phone 1]"],
    ["06 12 34 56 78", "[phone 1]"],
    ["06.12.24.26.28", "[phone 1]"],
    ["06-12-24-26-28", "[phone 1]"],
    ["06/12 24 26 28", "[phone 1]"],
    ["+33 6 12 34 56 78", "[phone 1]"],
    ["+33 (0)6 12 34 56 78", "[phone 1]"],
    ["612 34 56 78", "[phone 1]"],
    ["+44 20 7946 0958", "[phone 1]"],
    ["0470/12 34 56", "[phone 1]"],
    ["415·555·0132", "[phone 1]"],
    ["415 • 555 • 0132", "[phone 1]"],
    ["415_555_0132", "[phone 1]"],
    ["06 - 12 - 24 - 26 - 28", "[phone 1]"],
    ["$4155550132", "$[phone 1]"],
  ])("takes out the number in %j", (typed, words) => {
    expect(sent(typed)).toBe(words);
  });

  // Digits right after a number hid the whole of it. Break: the number sent, or your time or count lost with it.
  it.each([
    ["415-555-0132 2pm is best", "[phone 1] 2pm is best"],
    ["415-555-0132 (2 kids)", "[phone 1] (2 kids)"],
    ["call 415-555-0132 7:30", "call [phone 1] 7:30"],
    ["dinner at 7 415-555-0132", "dinner at 7 [phone 1]"],
    ["06 12 34 56 78 2pm", "[phone 1] 2pm"],
    ["+33 6 12 34 56 78 2pm", "[phone 1] 2pm"],
    ["07700900123 2pm", "[phone 1] 2pm"],
    ["555-0132 2pm", "[phone 1] 2pm"],
    ["2026-12-20 415-555-0132 9.30", "2026-12-20 [phone 1] 9.30"],
    ["$50 415-555-0132 12/20", "$50 [phone 1] 12/20"],
    ["$50 - 4155550132", "$50 - [phone 1]"],
    ["$50 - 415-555-0132", "$50 - [phone 1]"],
    ["$20 - 06 12 34 56 78", "$20 - [phone 1]"],
    ["12/20 10-12 415-555-0132", "12/20 10-12 [phone 1]"],
    ["415-555-0132 415-555-0199", "[phone 1] [phone 2]"],
    ["415-555-0132 / 415-555-0132", "[phone 1] / [phone 1]"],
  ])("finds the number in %j", (typed, words) => {
    expect(sent(typed)).toBe(words);
  });

  // When it isn't clear where a number ends, every digit goes. Break: part of a number sent.
  it.each([
    ["+44 7700 900123 2pm", "[phone 1]pm"],
    ["415-555-0132 1234", "[phone 1]"],
    ["+49 30 123 4567", "[phone 1]"],
    ["020 7946 0958 020 7946 0999", "[phone 1]"],
    ["4111 1111 1111 1111", "[phone 1]"],
    ["$20 – 5550132", "[phone 1]"],
    ["$20 - 555 0132", "[phone 1]"],
    ["12/20 06-12 34 56 78", "[phone 1]"],
  ])("takes out all of %j", (typed, words) => {
    expect(sent(typed)).toBe(words);
  });

  // A date, a time or a price isn't a number: masked, the AI couldn't use it. Break: one swapped for a marker.
  it.each([
    "2026-12-20",
    "9.30 - 10.45",
    "9.30-10.45",
    "2026-12-20, 9.30 - 10.45",
    "2026-12-20 - 2026-12-25",
    "12/20/2026",
    "20.12.2026 19.30",
    "12/20/2026 - 12/25/2026",
    "12/20/2026-12/25/2026",
    "12/20 - 12/27",
    "12/20-12/27",
    "01/02/26 09.30",
    "11/2026 - 01/2027",
    "$1,250.00",
    "$1250.00 - $1500.00",
    "$1200 - 1500",
    "12500.00",
    "€12.50 - 14.75",
    "7:30 to 10:45 for 12",
    "2026–12–20",
    "12 / 20 / 2026",
    "20. 12. 2026",
    "2026–12–20 – 2026–12–25",
    "in Lisbon 2019–2023",
    "2019-2023",
    "2026-12-20 10-12",
    "10-12 12/20",
    "party 12/20 11-1pm",
    "$50-100 12/20",
    "12/20 10-12 12/21 11-1",
  ])("leaves %j as you typed it", (typed) => {
    expect(sent(typed)).toBe(typed);
  });
});

// Tidying and Text drafts put your own details back. Break: a character of one changed, or one lost without a word.
describe("unmask", () => {
  it.each(["Call 415-555-0132 2pm, or (415) 555–0199 7:30", "06 12 34 56 78 +33 6 12 34 56 79 / 415/555/0132 x", "Ring +44 7700 900123 2pm, me@example.com"])(
    "puts back %j exactly",
    (typed) => {
      const { texts, kept } = mask([typed], 1);
      expect(texts[0]).not.toMatch(/\d{3}/);
      expect(unmask(texts[0] ?? "", kept)).toBe(typed);
    },
  );

  // Break: a marker the AI starts a sentence with ("[Phone 1] is my number") taken for someone else's, or left in.
  it("knows a marker written with a capital", () => {
    const { kept } = mask(["415-555-0132"], 1);
    const answer = "[Phone 1] is my number.";
    expect([unmask(answer, kept), putBack(answer, kept)]).toEqual(["415-555-0132 is my number.", "415-555-0132 is my number."]);
    expect([hasOtherMarker(answer, kept), hasOtherMarker("[Phone 2]", kept)]).toEqual([false, true]);
  });
});

// A friend's name goes without the number or email saved in it, as a nudge or draft may copy the name (from /code-review).
// Break: "Call Lena ()" or "Call Lena -" shown to you, a part of the name lost with the number, or a name that is only
// contact details sent as "()".
describe("nameSent", () => {
  it.each([
    ["Lena 415 555 0142", "Lena"],
    ["Lena (lena@x.com)", "Lena"],
    ["Lena <lena@x.com>", "Lena"],
    ["Lena (415 555 0142)", "Lena"],
    ["Lena (cell 415 555 0142)", "Lena"],
    ["Lena - 415 555 0142", "Lena"],
    ["Lena: 415 555 0142 / lena@x.com", "Lena"],
    ["Lena (work) 415 555 0142", "Lena (work)"],
    ["Sam 415 555 0142 K.", "Sam K."],
    ["Sam K.", "Sam K."],
    ["Lena (Bob)", "Lena (Bob)"],
    ["415 555 0142", "[phone 1]"],
    ["(lena@x.com)", "([email 1])"],
  ])("sends %j as %j", (saved, sentAs) => {
    expect(nameSent(saved, hiding())).toBe(sentAs);
  });
});

// The same names inside words. Break: a longer name cut short, another number lost with hers, a name with no spaces
// around it left with its marker, or two friends of one name sent with nothing to tell them apart.
describe("namesSent", () => {
  // Each friend's names. Ana's full name is her short one with the number.
  const names = [["Lena 415 555 0142"], ["Rachel ❤️ (rachel@x.com)"], ["李明 415 555 0143"], ["415 555 0144"], ["Sam K."], ["Jo 415 555 0145"], ["jo ❤️ 415 555 0146"], ["Ana", "Ana 415 555 0147"]];
  it.each([
    ["Dinner with lena 415 555 0142 at 7", "Dinner with lena at 7"],
    ["Lena 415 555 0142's book, Sam K. too", "Lena's book, Sam K. too"],
    ["Elena 415 555 0142", "Elena [phone 1]"],
    ["Lena, 628 555 0100", "Lena, [phone 7]"],
    ["Lena 415 555 0142 (work 628 555 0100)", "Lena (work [phone 7])"],
    ["Ana 415 555 0147", "Ana"],
    ["Call Rachel (rachel@x.com) and Rachel ❤️ (rachel@x.com)", "Call Rachel and Rachel"],
    ["给李明 415 555 0143打电话", "给李明打电话"],
    ["Text 415 555 0144", "Text [phone 3]"],
    ["Jo 415 555 0145 or Jo 415 555 0146", "Jo [phone 4] or Jo [phone 5]"],
  ])("sends %j as %j", (text, sentAs) => {
    expect(namesSent(names, hiding())(text)).toBe(sentAs);
  });
});
