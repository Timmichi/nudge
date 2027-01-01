import { describe, expect, it } from "vitest";
import { putBack } from "../src/modules/ai/contact-details.js";
import { checkedCards, fitsTitle, fitted, type CardForm, type PersonForm } from "../src/modules/ai/tell-cards.js";

// Nudge's cards, checked before the app sees them (specs/010-nudge-agent, "The AI calls" and decision 9's limits).
// Wed Jul 16 2031, 3 PM in New York.
const NOW = new Date("2031-07-16T19:00:00Z");
const NOAH = "6f1c1b7e-0000-4000-8000-000000000001";
// The friends sent with the message, by the ref Nudge picks them by: Noah, and two Sams.
const context = {
  friends: [
    { id: NOAH, ref: "f1" },
    { id: "6f1c1b7e-0000-4000-8000-000000000002", ref: "f2" },
    { id: "6f1c1b7e-0000-4000-8000-000000000003", ref: "f3" },
  ],
  today: "2031-07-16",
  timeZone: "America/New_York",
  // Two saved notes were sent: one written Mon Jul 14, one Mon Jun 2.
  noteDays: ["2031-07-14", "2031-06-02"],
  places: [],
  names: [],
  yours: [],
  // Noah's birthday is saved: Sat Aug 30 2031 is the next.
  birthdays: [{ friendId: NOAH, names: ["Noah"], next: "2031-08-30" }],
};
// A person as Nudge gives them: the name as written, the friend's ref, or the refs it's between.
const who = (name: string, friend: string | null = null, between: string[] = []): PersonForm => ({ name, friend, between });
const same = (text: string) => text;
const check = (...cards: CardForm[]) => checkedCards(cards, context, same, NOW, []);

const promise: CardForm = {
  kind: "promise",
  what: "Dinner with Noah",
  details: "",
  day: "2031-07-18",
  time: "19:00",
  friends: [who("Noah", "f1")],
  countsAs: "meet_up",
  pings: [{ day: "2031-07-18", time: "18:00" }],
  needed: [],
};
const reminder: CardForm = {
  kind: "reminder",
  what: "Send Sam the photos",
  details: "",
  friend: null,
  happensOn: "2031-07-20",
  pings: [{ day: "2031-07-18", time: "09:00" }],
  needed: [],
};
const note: CardForm = { kind: "note", line: "Noah starts at Acme Mon", friend: who("Noah", "f1") };

describe("checkedCards", () => {
  // Spec 010, "The AI calls" (Tim, 2026-12-20: "yes switch to the ai picking the friend"): a friend only from the list
  // sent, by ref; a person Nudge picked no friend for, or a ref not on the list, is a name to ask about. Break: an
  // unknown name dropped (the card silently for nobody), a made-up ref taken as a friend, or one of two Sams picked.
  it("takes the friend Nudge picked from the list, and lists the rest", () => {
    const people = [who("noah", "f1"), who("Lily"), who("Sam", null, ["f2", "f3"]), who("Max", "f9"), who(" ")];
    const [card] = check({ ...promise, friends: people }) ?? [];
    expect(card).toMatchObject({ friendIds: [NOAH], unknownNames: ["Lily", "Sam", "Max"] });
    expect(check({ ...note, friend: who("Lily") })).toEqual([{ kind: "note", line: note.line, friendId: null, unknownNames: ["Lily"] }]);
    expect(check({ ...reminder, friend: who("June", "f1") })?.[0]).toMatchObject({ friendId: NOAH, unknownNames: [] });
  });

  // Tim, 2026-12-18: a walk alone counted as a meet up. A promise with nobody on it keeps the kind Nudge chose, for a
  // friend added later (the app hides it; from /code-review of #590), as does one Nudge asks about. Break: the kind
  // lost, or a friend put on that Nudge didn't pick.
  it("keeps the kind on a card for just you, for a friend added later", () => {
    expect(check({ ...promise, what: "Write a thank-you card", countsAs: "give", friends: [] })?.[0]).toMatchObject({ friendIds: [], countsAs: "give" });
    expect(check({ ...promise, what: "Send Noah a photo", friends: [] })?.[0]).toMatchObject({ friendIds: [] });
    expect(check({ ...promise, what: "Dinner with Lily", friends: [who("Lily")] })?.[0]).toMatchObject({ unknownNames: ["Lily"], countsAs: "meet_up" });
  });

  // Decision 9: 1 to 5 cards, and what the save routes refuse, so a card shown can always be saved. Over → the whole
  // answer is thrown away. Break: one card over passing the rest, or a card the tap can't save.
  it("throws the answer away when any card is one the app can't save", () => {
    expect(check(promise, reminder, note)).not.toBeNull();
    for (const over of [
      [promise, promise, promise, promise, promise, promise],
      [],
      // What the save routes refuse: 6 friends on a promise, 21 pings.
      [{ ...promise, friends: ["Noah", "Ana", "Ben", "Cal", "Dee", "Eve"].map((name) => who(name)) }],
      [{ ...reminder, pings: Array.from({ length: 21 }, (_, i) => ({ day: "2031-07-18", time: `0${String(i % 10)}:${String(10 + i)}` })) }],
    ]) {
      expect(check(...over)).toBeNull();
    }
  });

  // Decision 9: a promise's What ≤ 40 as when you type a promise (Tim, 2026-12-16), a reminder's ≤ 140, Details ≤ 500,
  // a note's line ≤ 280. Over, it's cut at the last whole word that fits, and a What's full words go first in Details,
  // so a long title is never "Couldn't reach Nudge" (Claude review of #563, 2026-12-17). Break: a limit off by one, the
  // answer thrown away, a word cut in half, or the user's words lost.
  it("fits words over a limit to whole words, keeping a What's full words in Details", () => {
    expect(check({ ...promise, what: "x".repeat(40) })?.[0]).toMatchObject({ what: "x".repeat(40), details: "" });
    expect(check({ ...reminder, what: "x".repeat(140) })?.[0]).toMatchObject({ what: "x".repeat(140) });
    expect(check({ ...note, line: "x".repeat(280) })?.[0]).toMatchObject({ line: "x".repeat(280) });
    const flowers = "Send flowers to Priya's mom and her sister";
    expect(check({ ...promise, what: flowers, details: "She's in hospital." })?.[0]).toMatchObject({
      what: "Send flowers to Priya's mom",
      details: `${flowers}. She's in hospital.`,
    });
    expect(check({ ...promise, what: flowers, needed: ["what"] })?.[0]).toMatchObject({ what: "Send flowers to Priya's mom", details: flowers });
    // One word too long is cut at the limit.
    expect(check({ ...promise, what: "x".repeat(41) })?.[0]).toMatchObject({ what: "x".repeat(40), details: "x".repeat(41) });
    const errand = `Pick up ${"the big blue box ".repeat(9)}from the post office`;
    const [long] = check({ ...reminder, what: errand }) ?? [];
    expect(long).toMatchObject({ details: errand });
    const cut = long?.kind === "reminder" ? long.what : "";
    expect(Array.from(cut).length).toBeLessThanOrEqual(140);
    expect(Array.from(cut).length).toBeGreaterThan(120);
    expect(errand.startsWith(`${cut} `)).toBe(true);
    const [noted] = check({ ...note, line: "word ".repeat(60).trim() }) ?? [];
    expect(noted).toMatchObject({ line: `${"word ".repeat(56).trim()}…` });
    const [detailed] = check({ ...reminder, details: "word ".repeat(101).trim() }) ?? [];
    expect(detailed).toMatchObject({ details: `${"word ".repeat(100).trim()}…` });
  });

  // From /code-review of #563. Break: an emoji title cut that fits, half an emoji, a note's cut words gone with no
  // sign, or a reminder the save refuses (POST /v1/reminders counts UTF-16 units).
  it("fits by what each limit counts", () => {
    const game = "Watch the game with Noah 🇵🇹🇵🇹 and Sam 👍🏽";
    expect(check({ ...promise, what: game })?.[0]).toMatchObject({ what: game, details: "" });
    const [flags] = check({ ...promise, what: "🇵🇹".repeat(41) }) ?? [];
    expect(flags).toMatchObject({ what: "🇵🇹".repeat(40) });
    const [noted] = check({ ...note, line: "word ".repeat(60).trim() }) ?? [];
    expect(noted?.kind === "note" ? noted.line.endsWith("word…") : false).toBe(true);
    const [hotel] = check({ ...reminder, what: `Book the hotel 🏨 ${"near the old town ".repeat(9)}` }) ?? [];
    expect((hotel?.kind === "reminder" ? hotel.what : "x".repeat(141)).length).toBeLessThanOrEqual(140);
  });

  // A cut never ends inside one of your phone numbers or emails: the log masks your details whole ("415 555 0132" is
  // [phone 1]), so half of one would be kept unmasked. The cut goes back to before it, and Details keep it whole.
  // Break: "Ring our new landlord back on 415 555" on the card and in the log.
  it("never cuts a phone number or an email in two", () => {
    const number = "415 555 0132";
    const put = (text: string) => text.replace("[phone 1]", number);
    const ring = { ...promise, what: "Ring our new landlord back on [phone 1]", details: "" };
    expect(checkedCards([ring], context, put, NOW, [number])?.[0]).toMatchObject({
      what: "Ring our new landlord back",
      details: `Ring our new landlord back on ${number}`,
    });
    // 98 words, then "call 415 555 0132": over 500, and the cut fell after "415".
    const long = { ...reminder, details: `${"word ".repeat(98)}call [phone 1]` };
    const [cutDetails] = checkedCards([long], context, put, NOW, [number]) ?? [];
    expect(cutDetails?.kind === "reminder" ? cutDetails.details : "").toBe(`${"word ".repeat(98)}call…`);
    // A title that starts with a long email (from /code-review of #589): no cut fits outside it, so the email leaves the
    // title and Details keep it; a title that is only the email asks for the words. Break: the answer thrown away.
    const email = "jonathan.smithson@big-company-example.com";
    const putEmail = (text: string) => text.replace("[email 1]", email);
    const lease = { ...promise, what: "[email 1] lease renewal", details: "" };
    expect(checkedCards([lease], context, putEmail, NOW, [email])?.[0]).toMatchObject({ what: "lease renewal", details: `${email} lease renewal` });
    const only = { ...promise, what: "[email 1]", details: "" };
    expect(checkedCards([only], context, putEmail, NOW, [email])?.[0]).toMatchObject({ what: "", details: email, needed: ["what"] });
    expect(fitted(`${email} lease renewal`, "", fitsTitle, [email])).toEqual({ what: "lease renewal", details: `${email} lease renewal` });
    const longEmail = `${"x".repeat(150)}@example.com`;
    const mail = { ...reminder, what: "[email 1]", details: "" };
    const [asks] = checkedCards([mail], context, (text) => text.replace("[email 1]", longEmail), NOW, [longEmail]) ?? [];
    expect(asks).toMatchObject({ what: "", details: longEmail, needed: ["what"] });
  });

  // Spec 010, "A clear ask gets its card at once ... It asks only when something it needs is missing". Tim's 4 cards on
  // staging (2026-12-22) came with "needed" on fields the model had filled (a promise's title, a reminder's ping), so
  // their buttons stayed grey and none could be saved. Break: the model's needed passed through as it wrote it.
  it("asks only for what a card is really missing", () => {
    expect(check({ ...promise, needed: ["what"] })?.[0]).toMatchObject({ what: "Dinner with Noah", needed: [] });
    expect(check({ ...promise, needed: ["what", "day"] })?.[0]).toMatchObject({ needed: [] });
    expect(check({ ...reminder, needed: ["what", "pings"] })?.[0]).toMatchObject({ pings: [{ day: "2031-07-18", time: "09:00" }], needed: [] });
    // Nor is a ping on a reminder with a day: it waits in the tray that day (Tim, 2026-12-22).
    expect(check({ ...reminder, pings: [], needed: ["pings"] })?.[0]).toMatchObject({ happensOn: "2031-07-20", pings: [], needed: [] });
    // Still asked: a reminder with no ping and no day, and a promise with no day.
    expect(check({ ...reminder, happensOn: null, pings: [], needed: ["pings"] })?.[0]).toMatchObject({ needed: ["pings"] });
    expect(check({ ...promise, day: null, needed: ["day"] })?.[0]).toMatchObject({ needed: ["day"] });
  });

  // Spec: "a promise's day is today or later; a reminder pings in the future", and a field the message didn't give is
  // left empty and listed as needed. A ping or a reminder's day already past, or one no one can read, is left off, and a reminder left with no
  // ping asks when ("Remind me Friday" on Friday afternoon; from /code-review), so one past ping never throws the whole
  // answer away. Break: a past date or a made-up time shown on a card, or the answer lost for a past ping.
  it("takes days and pings only when they're to come, and an empty day only when it's needed", () => {
    expect(check({ ...promise, day: null, needed: ["day"] })).not.toBeNull();
    expect(check({ ...promise, what: "", needed: ["what"] })).not.toBeNull();
    expect(check({ ...promise, day: null })).toBeNull();
    // A date already past (a wrong year copied) is no day, so the card asks which day instead of the answer being lost
    // (from /code-review of #564). Break: the past date on the card, or "Couldn't reach Nudge".
    expect(check({ ...promise, day: "2031-07-15" })?.[0]).toMatchObject({ day: null, needed: expect.arrayContaining(["day"]) as unknown });
    // Times as people write them are read; words that aren't a time leave it empty, never the whole answer lost
    // ("Drop off soup for Sam tomorrow morning", evals). Break: "morning" throwing the answer away, or made up as a time.
    expect(check({ ...promise, time: "7pm" })?.[0]).toMatchObject({ time: "19:00" });
    expect(check({ ...promise, time: "morning" })?.[0]).toMatchObject({ time: null });
    expect(check({ ...reminder, pings: [{ day: "2031-07-17", time: "9am" }] })?.[0]).toMatchObject({ pings: [{ day: "2031-07-17", time: "09:00" }] });
    // "Remind me Sunday to…" with the day put in happensOn and no ping is that day with no ping, as one made by hand
    // (Tim, 2026-12-22: a reminder pings only when it has a time). Break: the old 9 AM ping added, or the card asking
    // when.
    expect(check({ ...reminder, pings: [] })?.[0]).toMatchObject({ happensOn: "2031-07-20", pings: [], needed: [] });
    const past = { day: "2031-07-16", time: "09:00" };
    // A time the user asked for that has gone by is never dropped quietly: the card asks when (from /code-review).
    expect(check({ ...reminder, pings: [past] })?.[0]).toMatchObject({ happensOn: "2031-07-20", pings: [], needed: ["pings"] });
    // "Remind me Saturday to…" written as a ping with no time is that day with no ping; with a day of its own, an
    // untimed ping asked for ("the day before") stays at 9 AM. Break: the model's untimed ping made a 9 AM ping.
    expect(check({ ...reminder, happensOn: null, pings: [{ day: "2031-07-19", time: null }] })?.[0]).toMatchObject({
      happensOn: "2031-07-19",
      pings: [],
      needed: [],
    });
    expect(check({ ...reminder, pings: [{ day: "2031-07-19", time: null }] })?.[0]).toMatchObject({
      happensOn: "2031-07-20",
      pings: [{ day: "2031-07-19", time: "09:00" }],
    });
    // "Before Friday" is Friday too (from /code-review). Break: its untimed ping kept at 9 AM.
    expect(check({ ...reminder, happensOn: "before Friday", pings: [{ day: "before Friday", time: null }] })?.[0]).toMatchObject({ happensOn: "2031-07-18", pings: [] });
    expect(check({ ...promise, pings: [past] })?.[0]).toMatchObject({ pings: [] });
    expect(check({ ...reminder, happensOn: "2031-07-15", pings: [past] })?.[0]).toMatchObject({
      happensOn: null,
      pings: [],
      needed: ["pings"],
    });
    // "Remind me the day before" a dinner tomorrow, said at 3 PM, is today: 9 AM has passed, so it's an hour from now,
    // as a reminder made by hand for today (rules/reminders.ts). Break: the ping dropped, or set at a 9 AM gone by.
    expect(check({ ...promise, day: "2031-07-17", pings: [{ day: "the day before", time: null }] })?.[0]).toMatchObject({
      pings: [{ day: "2031-07-16", time: "16:00" }],
      needed: [],
    });
    // The plan's own day with no time, as the model wrote "remind me an hour before" in a follow-up (evals.md, "Add a
    // reminder"), is a promise's default made by hand: an hour before its time. "the morning of" stays 9 AM.
    for (const day of ["2031-07-18", "that day", "Friday"]) {
      expect(check({ ...promise, pings: [{ day, time: null }] })?.[0]).toMatchObject({ pings: [{ day: "2031-07-18", time: "18:00" }] });
    }
    expect(check({ ...promise, pings: [{ day: "the morning of", time: null }] })?.[0]).toMatchObject({ pings: [{ day: "2031-07-18", time: "09:00" }] });
    // "an hour before" counts from the plan's time, whatever time the model wrote.
    expect(check({ ...promise, pings: [{ day: "an hour before", time: "09:00" }] })?.[0]).toMatchObject({ pings: [{ day: "2031-07-18", time: "18:00" }] });
    // A past day with no time is left off too, never moved to an hour from now (from /code-review).
    expect(check({ ...reminder, pings: [{ day: "2031-07-01", time: null }] })?.[0]).toMatchObject({ pings: [], needed: ["pings"] });
    expect(check({ ...reminder, happensOn: null, pings: [{ day: "2031-07-01", time: null }] })?.[0]).toMatchObject({ pings: [], needed: ["pings"] });
    // A day no one can read is left off the same way (rules/day-words.ts).
    expect(check({ ...reminder, pings: [{ day: "2031-07-32", time: "09:00" }] })?.[0]).toMatchObject({ pings: [], needed: ["pings"] });
  });
});

describe("a reminder pings only when it has a time", () => {
  const untimed = (day: string) => ({ day, dayAsDate: "", time: null, timeWords: "" });

  // Spec 010, "Days come from the user's own words" (Tim, 2026-12-22). The model may write the day as a ping, or in both
  // places. Break: a 9 AM ping nobody asked for, or a day-only reminder that asks when.
  it("reads a ping with no time as the reminder's day", () => {
    for (const day of ["Sunday", "that day", "2031-07-20"]) {
      expect(check({ ...reminder, pings: [untimed(day)] })?.[0]).toMatchObject({ happensOn: "2031-07-20", pings: [], needed: [] });
    }
    // Its own day has gone by ("Noah had surgery yesterday, remind me Friday to check on him").
    expect(check({ ...reminder, happensOn: "2031-07-15", pings: [untimed("Friday")] })?.[0]).toMatchObject({
      happensOn: "2031-07-18",
      pings: [],
      needed: [],
    });
  });

  // Break: "that morning" read as only its day, "Friday and Sunday" with one of them gone, or a time code can't read
  // dropped with no question.
  it("keeps every day and time you gave, or asks", () => {
    expect(check({ ...reminder, pings: [untimed("that morning")] })?.[0]).toMatchObject({ pings: [{ day: "2031-07-20", time: "09:00" }] });
    const twoDays = { happensOn: "2031-07-20", pings: [{ day: "2031-07-18", time: "09:00" }], needed: [] };
    expect(check({ ...reminder, happensOn: null, pings: [untimed("Friday"), untimed("Sunday")] })?.[0]).toMatchObject(twoDays);
    // From /code-review: the latest is the day, in whatever order they come and with a time or not.
    expect(check({ ...reminder, happensOn: null, pings: [untimed("Sunday"), untimed("Friday")] })?.[0]).toMatchObject(twoDays);
    const sundayAt5 = { day: "Sunday", dayAsDate: "", time: "17:00", timeWords: "5pm" };
    expect(check({ ...reminder, happensOn: null, pings: [untimed("Friday"), sundayAt5] })?.[0]).toMatchObject({
      happensOn: "2031-07-20",
      pings: [{ day: "2031-07-18", time: "09:00" }, { day: "2031-07-20", time: "17:00" }],
    });
    // A morning asked for is 9 AM, as "that morning" is (from /code-review).
    const at9 = { happensOn: "2031-07-17", pings: [{ day: "2031-07-17", time: "09:00" }], needed: [] };
    for (const happensOn of [null, "tomorrow"]) {
      expect(check({ ...reminder, happensOn, pings: [untimed("tomorrow morning")] })?.[0]).toMatchObject(at9);
    }
    expect(check({ ...reminder, happensOn: "tomorrow morning", pings: [] })?.[0]).toMatchObject(at9);
    expect(check({ ...reminder, happensOn: "Sunday morning", pings: [untimed("Sunday")] })?.[0]).toMatchObject({
      happensOn: "2031-07-20",
      pings: [{ day: "2031-07-20", time: "09:00" }],
    });
    // A day code did read is never swapped for a later ping's, even when the model reads the month as its 1st, gone by.
    expect(check({ ...reminder, happensOn: "in July", happensOnAsDate: "2031-07-01", pings: [untimed("Friday")] })?.[0]).toMatchObject({
      happensOn: "2031-07-16",
      pings: [{ day: "2031-07-18", time: "09:00" }],
    });
    // A time code can't read is asked for, even with another good ping on the card (from /code-review).
    const afterLunch = { ...untimed("Sunday"), timeWords: "after lunch" };
    expect(check({ ...reminder, happensOn: null, pings: [untimed("Friday"), afterLunch] })?.[0]).toMatchObject({
      pings: [{ day: "2031-07-18", time: "09:00" }],
      needed: ["pings"],
    });
    // Counted back past today is today, and still a ping that was asked for (from /code-review).
    expect(check({ ...reminder, happensOn: "today", pings: [untimed("the day before")] })?.[0]).toMatchObject({
      happensOn: "2031-07-16",
      pings: [{ day: "2031-07-16" }],
    });
    // A day code can't read is never swapped for the ping's (from /code-review): the pings stay as they are.
    const august = { happensOn: "the last Saturday of August", happensOnAsDate: "2031-08-30" };
    expect(check({ ...reminder, ...august, pings: [untimed("the day before"), untimed("Friday")] })?.[0]).toMatchObject({
      happensOn: null,
      pings: [{ day: "2031-07-18", time: "09:00" }],
    });
    expect(check({ ...reminder, happensOn: null, pings: [{ ...untimed("Friday"), timeWords: "after lunch" }] })?.[0]).toMatchObject({
      pings: [],
      needed: ["pings"],
    });
  });
});

describe("days and times read by code", () => {
  // From the real-AI run of 2026-12-31: "Dinner with Noah Fri 7", then "add Sam", came back with the day as "Fri 7".
  // Break: a change to who's coming loses the day, or the model's other date is dropped without asking.
  it("reads a day without the time the model left on it", () => {
    const fri = { ...promise, day: "Fri 7", timeWords: "7", pings: [] };
    expect(check({ ...fri, dayAsDate: "2031-07-18" })?.[0]).toMatchObject({ day: "2031-07-18", time: "19:00", needed: [] });
    expect(check({ ...fri, dayAsDate: "2031-07-25" })?.[0]).toMatchObject({ day: null, needed: ["day"] });
  });

  // From /code-review. Break: "remind me Fri 7" loses its ping, or an end date loses its number ("until Jul 25" at 25).
  it("reads a ping's day without its time too, and leaves a repeat's dates whole", () => {
    const ping = { day: "Fri 7", time: "", timeWords: "7pm" };
    expect(check({ ...promise, pings: [{ ...ping, timeWords: "7" }] })?.[0]).toMatchObject({ pings: [{ day: "2031-07-18", time: "19:00" }] });
    const until = { ...promise, day: "every Friday until Aug 7", dayAsDate: null, timeWords: "7", pings: [] };
    expect(check(until)?.[0]).toMatchObject({ day: "2031-07-18", repeat: { endsOn: "2031-08-07" } });
    expect(check({ ...reminder, happensOn: "Fri 7", happensOnAsDate: null, pings: [{ day: "that day", time: "", timeWords: "7" }] })?.[0]).toMatchObject({ happensOn: "2031-07-18" });
  });

  // From the same run: the ping's words came in both fields. Break: the ping you asked for is left off.
  it("keeps a ping whose time words only repeat how long before", () => {
    const ping = { day: "2 hours before", time: "", timeWords: "2 hours before" };
    expect(check({ ...promise, pings: [ping] })?.[0]).toMatchObject({ pings: [{ day: "2031-07-18", time: "17:00" }] });
  });

  // Spec 010, "Days and times come from code": code reads the user's words and checks the model's date for them. Break:
  // the model's date used when code reads the words another way, or one of the two picked instead of asking.
  it("asks which day when the model's date isn't the one the words mean", () => {
    // Wed Jul 16 2031: "Friday" is Jul 18.
    expect(check({ ...promise, day: "Friday", dayAsDate: "2031-07-18" })?.[0]).toMatchObject({ day: "2031-07-18", needed: [] });
    expect(check({ ...promise, day: "Friday", dayAsDate: "2031-07-25" })?.[0]).toMatchObject({ day: null, needed: ["day"] });
    expect(check({ ...reminder, happensOn: "Sunday", happensOnAsDate: "2031-07-27" })?.[0]).toMatchObject({ happensOn: null });
    // With no ping of its own it asks when, instead of a reminder that never pings (from /code-review).
    expect(check({ ...reminder, happensOn: "Sunday", happensOnAsDate: "2031-07-27", pings: [] })?.[0]).toMatchObject({
      happensOn: null,
      pings: [],
      needed: ["pings"],
    });
    // "" is no reading, as the answer has it.
    expect(check({ ...promise, day: "Friday", dayAsDate: "" })?.[0]).toMatchObject({ day: "2031-07-18" });
    // A ping on the plan's own day ("Friday", read as that day's default) is checked too.
    expect(check({ ...promise, day: "Friday", pings: [{ day: "Friday", dayAsDate: "2031-07-25", time: null }] })?.[0]).toMatchObject({ pings: [] });
    expect(check({ ...reminder, pings: [{ day: "Friday", dayAsDate: "2031-07-25", time: "09:00" }] })?.[0]).toMatchObject({
      pings: [],
      needed: ["pings"],
    });
    // "the day before" is counted from the card's day, which was checked already.
    expect(check({ ...promise, pings: [{ day: "the day before", dayAsDate: null, time: "09:00" }] })?.[0]).toMatchObject({
      pings: [{ day: "2031-07-17", time: "09:00" }],
    });
  });

  // The same section: on Wed, Dec 30, 2026 the model read "Friday" as Jan 2 in 6 of 48 tries, and the card lost its day.
  const sent = (message: string, card: CardForm) =>
    checkedCards([card], { ...context, today: "2026-12-30", noteDays: ["2026-12-28"], yours: [message] }, same, new Date("2026-12-30T20:00:00Z"), [])?.[0];
  const friday = { ...promise, day: "Friday", dayAsDate: "2027-01-02", pings: [] };

  // Dec 28's real-AI run: both days a day late, and both cards lost them. Break: "Which day do you want to help Noah
  // move?" asked of someone who typed both.
  it("keeps code's dates for two weekdays with a card each", () => {
    const both = (saturday: string, sunday: string) => {
      const move = { ...promise, what: "Help Noah move", pings: [] };
      const cards = [{ ...move, day: "Saturday", dayAsDate: saturday }, { ...move, day: "Sunday", dayAsDate: sunday }];
      const said = { ...context, today: "2026-12-30", yours: ["I'll help Noah move on Saturday and Sunday"] };
      return checkedCards(cards, said, same, new Date("2026-12-30T20:00:00Z"), [])?.map((card) => (card.kind === "promise" ? [card.day, card.needed] : null));
    };
    const right = [["2027-01-02", []], ["2027-01-03", []]];
    expect(both("2027-01-03", "2027-01-04")).toEqual(right);
    // With the year that is ending, too.
    expect(both("2026-01-03", "2026-01-04")).toEqual(right);
    expect(both("2027-01-03", "2027-01-02")).toEqual([[null, ["day"]], [null, ["day"]]]);
  });

  // Break: "Which day do you want to have dinner with Noah?" asked of someone who typed the day.
  it("keeps code's date for a weekday you typed when the model is a day off", () => {
    expect(sent("dinner with Noah Friday", friday)).toMatchObject({ day: "2027-01-01", needed: [] });
    // A reminder's day, and a ping with its time, are kept the same way.
    const photos = { ...reminder, happensOn: "Friday", happensOnAsDate: "2027-01-02", pings: [] };
    expect(sent("remind me to send Sam the photos Friday", photos)).toMatchObject({ happensOn: "2027-01-01", pings: [], needed: [] });
    const at5 = [{ day: "Friday", dayAsDate: "2027-01-02", time: "17:00", timeWords: "5pm" }];
    expect(sent("remind me Friday at 5pm to send Sam the photos", { ...photos, pings: at5 })).toMatchObject({
      happensOn: "2027-01-01",
      pings: [{ day: "2027-01-01", time: "17:00" }],
      needed: [],
    });
    // A ping the model counted from its own wrong Friday is the day before the right one, not lost (from /code-review).
    const dayBefore = [{ day: "the day before", dayAsDate: "2027-01-01", time: null }];
    expect(sent("dinner with Noah Friday, remind me the day before", { ...friday, pings: dayBefore })).toMatchObject({
      day: "2027-01-01",
      pings: [{ day: "2026-12-31", time: "09:00" }],
    });
    // "That day" with no time is no ping, though the model dated it by its own wrong Friday (from /code-review).
    const thatDay = [{ day: "that day", dayAsDate: "2027-01-02", time: null }];
    expect(sent("remind me to send Sam the photos Friday", { ...photos, pings: thatDay })).toMatchObject({ happensOn: "2027-01-01", pings: [] });
    // Written as a ping with no time only, it's the reminder's day.
    const asPing = { ...reminder, happensOn: "", happensOnAsDate: "", pings: [{ day: "Friday", dayAsDate: "2027-01-02", time: null }] };
    expect(sent("remind me Friday to send Sam the photos", asPing)).toMatchObject({ happensOn: "2027-01-01", pings: [], needed: [] });
  });

  // The same day: the model wrote Jan 2 of the year that is ending. Break: "Which day do you want to have dinner with
  // Noah?" asked of someone who typed the day, or a ping lost.
  it("keeps a day in the new year the model wrote with the old one", () => {
    const saturday = { ...promise, day: "Saturday", dayAsDate: "2026-01-02", pings: [{ day: "the day before", dayAsDate: "2026-01-01", time: "09:00" }] };
    expect(sent("dinner with Noah Saturday", saturday)).toMatchObject({ day: "2027-01-02", pings: [{ day: "2027-01-01", time: "09:00" }], needed: [] });
    // Kept too on a later message, which doesn't type the day again.
    expect(sent("8 works", saturday)).toMatchObject({ day: "2027-01-02", needed: [] });
    const photos = { ...reminder, happensOn: "Saturday", happensOnAsDate: "2026-01-02", pings: [{ day: "Saturday", dayAsDate: "2026-01-02", time: "17:00" }] };
    expect(sent("8 works", photos)).toMatchObject({ happensOn: "2027-01-02", pings: [{ day: "2027-01-02", time: "17:00" }], needed: [] });
    // Counted from the day a note was written, Dec 28.
    expect(sent("8 works", { ...saturday, dayFromNote: 1 })).toMatchObject({ day: "2027-01-02", needed: [] });
    // Another day of the old year is still another day, and so is one a few days ago.
    for (const dayAsDate of ["2026-01-09", "2026-12-26"]) expect(sent("8 works", { ...saturday, dayAsDate })).toMatchObject({ day: null, needed: ["day"] });
  });

  // From /code-review: a day that has been ("Noah had surgery March 5, remind me Friday to check on him") still gives way
  // to the ping's. Break: a reminder for next March, or one with no day, pinging Friday at a 9 AM nobody asked for.
  it("keeps a day long gone by as gone by", () => {
    const friday = { day: "Friday", dayAsDate: "2027-01-01", time: null };
    for (const happensOn of ["March 5, 2026", "last March", "March 5"]) {
      expect(sent("remind me Friday to check on him", { ...reminder, happensOn, happensOnAsDate: "2026-03-05", pings: [friday] })).toMatchObject({
        happensOn: "2027-01-01",
        pings: [],
        needed: [],
      });
    }
  });

  // From Dec 28's real-AI run: "no, just this Tuesday" to a card for every Tuesday. Break: it asks which day.
  it("reads just this Tuesday as that day", () => {
    const tuesday = { ...promise, day: "just this Tuesday", dayAsDate: "2027-01-05", pings: [] };
    expect(sent("no, just this Tuesday", tuesday)).toMatchObject({ day: "2027-01-05", needed: [] });
    expect(sent("no, just this Tuesday", { ...tuesday, dayAsDate: "2026-01-05" })).toMatchObject({ day: "2027-01-05", needed: [] });
  });

  // Break: one of two days picked quietly (Tim, 2026-12-20), when the message names two, or the weekday isn't this
  // message's.
  it("still asks when the weekday isn't all this message says about the day", () => {
    const asks = { day: null, needed: ["day"] };
    expect(sent("dinner with Noah next Friday", { ...friday, day: "next Friday", dayAsDate: "2027-01-01" })).toMatchObject(asks);
    // The model left "next" out.
    expect(sent("dinner with Noah next Friday", { ...friday, dayAsDate: "2027-01-08" })).toMatchObject(asks);
    expect(sent("dinner with Noah Friday or Saturday", friday)).toMatchObject(asks);
    // "Dinner with Noah next week", then "Friday" to "Which day?": the model's Jan 8 is right (from /code-review).
    expect(sent("Friday", { ...friday, dayAsDate: "2027-01-08" })).toMatchObject(asks);
    // The open card's day, copied back on a change to something else.
    expect(sent("add Sam", friday)).toMatchObject(asks);
    // A note's Friday, counted from the Monday it was written.
    expect(sent("make a plan for the Friday thing", { ...friday, dayFromNote: 1 })).toMatchObject(asks);
  });

  // Break: "7" for dinner left at the model's 7 AM when the words say 7 PM, or a made-up time kept.
  it("takes the time the user's words mean", () => {
    expect(check({ ...promise, time: "19:00", timeWords: "7" })?.[0]).toMatchObject({ time: "19:00" });
    expect(check({ ...promise, time: "07:00", timeWords: "7pm" })?.[0]).toMatchObject({ time: null });
    expect(check({ ...promise, time: "18:00", timeWords: "7" })?.[0]).toMatchObject({ time: null });
    // A ping's time read two ways is no ping, never moved to 9 AM: "Remind me Saturday at 6" (from /code-review).
    expect(check({ ...reminder, pings: [{ day: "Saturday", time: "06:30", timeWords: "6" }] })?.[0]).toMatchObject({ pings: [], needed: ["pings"] });
  });
});

describe("days from a saved note", () => {
  // Coordinator, 2026-12-20 (Tim worried Nudge misreads "going to X on X date" in a note): day words in a note count
  // from the day it was written, and a day gone by is none. Break: a note's "in 2 weeks" counted from today, a passed
  // day kept on the card, or a note number that wasn't sent read as today.
  it("counts a note's day words from the day it was written", () => {
    expect(check({ ...promise, day: "in 2 weeks", dayFromNote: 1 })?.[0]).toMatchObject({ day: "2031-07-28" });
    expect(check({ ...promise, day: "in 2 weeks", dayFromNote: 0 })?.[0]).toMatchObject({ day: "2031-07-30" });
    expect(check({ ...promise, day: "in a week", dayFromNote: 2 })?.[0]).toMatchObject({ day: null, needed: ["day"] });
    expect(check({ ...promise, day: "in 2 weeks", dayFromNote: 3 })?.[0]).toMatchObject({ day: null, needed: ["day"] });
    // A reminder from a note whose day has gone by gets no ping, even one whose words would be a day still to come
    // ("Friday" from Jun 2 is Jun 6), and asks when (from /code-review). Break: a ping read from today instead.
    expect(check({ ...reminder, happensOn: "in a week", dayFromNote: 2, pings: [{ day: "Friday", time: "09:00" }] })?.[0]).toMatchObject({
      happensOn: null,
      pings: [],
      needed: ["pings"],
    });
    // A ping's own day words count from the note's day too: "in 2 weeks" from Jul 14 is Jul 28.
    expect(check({ ...reminder, happensOn: "in 2 weeks", dayFromNote: 1, pings: [{ day: "in 2 weeks", time: "09:00" }] })?.[0]).toMatchObject({
      happensOn: "2031-07-28",
      pings: [{ day: "2031-07-28", time: "09:00" }],
    });
  });
});

describe("a birthday on a card", () => {
  const untimed = (day: string, dayAsDate = "") => ({ day, dayAsDate, time: null, timeWords: "" });
  const forNoah = { ...reminder, what: "Noah's birthday", friend: who("Noah", "f1") };
  const twoWeeksBefore = { happensOn: "2031-08-30", pings: [{ day: "2031-08-16", time: "09:00" }], needed: [], friendId: NOAH };

  // Spec 010, "Say what Nudge already does, then ask" (Tim, 2026-12-23): "remind me two weeks before Noah's birthday" is
  // a reminder for the birthday with a ping two weeks before, wherever Nudge wrote the words. Break: the card asking
  // when, the ping's day taken as the birthday, or no ping at all.
  it("is the birthday, with the ping counted back from it", () => {
    for (const card of [
      { happensOn: "Noah's birthday", happensOnAsDate: "2031-08-30", pings: [untimed("two weeks before", "2031-08-16")] },
      { happensOn: "his birthday", pings: [untimed("two weeks before Noah's birthday")] },
      { happensOn: null, pings: [untimed("two weeks before Noah's birthday", "2031-08-16")] },
      { happensOn: "two weeks before Noah's birthday", happensOnAsDate: "2031-08-16", pings: [] },
      { happensOn: "two weeks before his birthday", happensOnAsDate: "2031-08-16", pings: [untimed("two weeks before his birthday", "2031-08-16")] },
      // From /code-review: counted back twice, the ping came four weeks before.
      { happensOn: "two weeks before Noah's birthday", pings: [untimed("two weeks before")] },
      { happensOn: "two weeks before Noah's birthday", happensOnAsDate: "2031-08-16", pings: [untimed("2 weeks before", "2031-08-16")] },
    ]) {
      expect(check({ ...forNoah, ...card })?.[0], JSON.stringify(card)).toMatchObject(twoWeeksBefore);
    }
  });

  // Spec 010: a day with no time gets no ping. Break: a ping nobody asked for.
  it("has no ping on the day unless a time was given", () => {
    expect(check({ ...forNoah, happensOn: "Noah's birthday", pings: [] })?.[0]).toMatchObject({ happensOn: "2031-08-30", pings: [], needed: [] });
    expect(check({ ...forNoah, happensOn: "Noah's birthday", pings: [{ day: "his birthday", time: "08:00", timeWords: "8am" }] })?.[0]).toMatchObject({
      pings: [{ day: "2031-08-30", time: "08:00" }],
    });
    // A time on a day counted back stays on that day.
    const at6 = { day: "that day", dayAsDate: "2031-08-16", time: "18:00", timeWords: "6pm" };
    expect(check({ ...forNoah, happensOn: "two weeks before Noah's birthday", happensOnAsDate: "2031-08-16", pings: [at6] })?.[0]).toMatchObject({
      pings: [{ day: "2031-08-16", time: "18:00" }],
      needed: [],
    });
  });

  // From /code-review: "the day before" a plan that is itself the day before the birthday. Break: Nudge's own date for the
  // ping passed over, and the ping lost.
  it("keeps a ping counted from the day before the birthday", () => {
    const card = { ...forNoah, what: "Buy wine", happensOn: "the day before Noah's birthday", pings: [untimed("the day before", "2031-08-28")] };
    expect(check(card)?.[0]).toMatchObject({ happensOn: "2031-08-29", pings: [{ day: "2031-08-28", time: "09:00" }], needed: [] });
  });

  // From /code-review. Break: 6 PM lost without a word, or moved to the birthday, beside a ping that says the day again.
  it("keeps a time given for the day counted back", () => {
    for (const [day, dayAsDate] of [["that day", ""], ["that day", "2031-08-16"], ["that evening", ""]] as const) {
      const at6 = { day, dayAsDate, time: "18:00", timeWords: "6pm" };
      for (const again of ["two weeks before", "two weeks before Noah's birthday"]) {
        const card = check({ ...forNoah, happensOn: "two weeks before Noah's birthday", pings: [untimed(again), at6] })?.[0];
        expect(card, `${again} ${day} ${dayAsDate}`).toMatchObject({ happensOn: "2031-08-30", needed: [] });
        expect(card?.kind === "reminder" ? card.pings : []).toContainEqual({ day: "2031-08-16", time: "18:00" });
      }
    }
  });

  // From /code-review: "remind me two weeks and one week before". Break: the first one lost without a word.
  it("keeps both days counted back, the one written as the reminder's day too", () => {
    const both = { pings: [{ day: "2031-08-16", time: "09:00" }, { day: "2031-08-23", time: "09:00" }], happensOn: "2031-08-30", needed: [] };
    for (const day of ["one week before Noah's birthday", "a week before his birthday"]) {
      const card = { ...forNoah, happensOn: "two weeks before Noah's birthday", happensOnAsDate: "2031-08-16", pings: [untimed(day, "2031-08-23")] };
      expect(check(card)?.[0], day).toMatchObject(both);
    }
  });

  // Break: Nudge's own sum wins over code's when they disagree.
  it("asks when Nudge's date isn't the saved birthday", () => {
    expect(check({ ...forNoah, happensOn: "Noah's birthday", happensOnAsDate: "2031-08-29", pings: [] })?.[0]).toMatchObject({ happensOn: null, needed: ["pings"] });
  });

  it("is a promise's day too", () => {
    expect(check({ ...promise, day: "Noah's birthday", dayAsDate: "2031-08-30", time: null, pings: [] })?.[0]).toMatchObject({ day: "2031-08-30" });
    expect(check({ ...promise, day: "the day before Noah's birthday", time: null, pings: [] })?.[0]).toMatchObject({ day: "2031-08-29" });
    // From /code-review: a day already gone by asks which day. Break: dinner offered for today.
    expect(check({ ...promise, day: "ten weeks before Noah's birthday", time: null, pings: [] })?.[0]).toMatchObject({ day: null, needed: ["day"] });
  });
});

describe("putBack", () => {
  // Decision 11: your own details come back where the card used their marker; any other marker is taken out. Break: a
  // marker shown on a card, or a detail from a note put back.
  it("puts back your details and takes out any other marker", () => {
    const kept = new Map([["[phone 1]", "415 555 0132"]]);
    expect(putBack("Call [phone 1] to book, or [email 2]", kept)).toBe("Call 415 555 0132 to book, or");
    expect(putBack("Write to [email 1]", new Map([["[email 1]", "a$$b@example.com"]]))).toBe("Write to a$$b@example.com");
  });
});
