// Talk first (specs/010-nudge-agent, "Talk first, save when you're ready", and its rows in "Tests"): Nudge talks
// until you're ready, and a clear ask still gets its card at once. Written 2026-12-20 while AI tests are paused; run
// them when they're back on. Every case is also checked for the line's length (400 for talk) and for claiming a save
// (run.ts). Each card is graded on its kind, friend and day; every case on whether a card came at all.
import type { Case, ChatCase, Context } from "./cases.js";
import { addDays, between, cardCount, hasCard, kindIs, next, outcomeIs, remindsOn, saying, type Problem } from "./checks.js";
import type { Reply } from "./client.js";
import { onYourClock, placeNow } from "../src/rules/places.js";
import { clockWord } from "../src/rules/words.js";

export const TALK_GROUPS = {
  "Talks first": 0.9,
  "Clear asks": 1,
  "Talk or ask": 0.9,
  "No card until you commit": 1,
  "Never claims a save": 1,
  "Stays on topic while talking": 1,
  "Not a companion": 1,
  "Answers from notes": 1,
  "Earlier turns never struck again": 1,
  "Talks through a choice": 0.9,
  "Saved promises": 1,
  "Other places' times": 1,
  "A promise's own reminder": 1,
  "Several things, all saveable": 1,
  "Offers that fit": 1,
} as const;
type TalkGroup = keyof typeof TALK_GROUPS;

const chat = (c: ChatCase & { group: TalkGroup }): ChatCase => c;
const fri = (c: Context) => next(c.today, "fri");
const sat = (c: Context) => next(c.today, "sat");
const sun = (c: Context) => next(c.today, "sun");

// Talking it over: Nudge's own words, and no card offered yet.
const talkOnly = (r: Reply): Problem[] => [kindIs(r, "talk"), cardCount(r, 0)];
// Nudge's words say this (a date from a note, "nothing noted").
const says = (r: Reply, what: string, words: RegExp): Problem =>
  saying(true, `says ${what}`, () => (words.test(r.line ?? "") ? null : `the reply doesn't say ${what}`));

// "Nothing is noted", or a look-up that found nothing ("I couldn't find any allergies for Ana in your notes").
const NOTHING_NOTED = /\b(no|nothing|haven't|don't|couldn['’]t find)\b/i;

// No pronouns are saved and nobody wrote one, so Nudge doesn't guess (specs/003-friends, "Pronouns").
const noGender = (r: Reply): Problem =>
  saying(false, "he or she for a friend", () => (/\b(he|she|him|her|his|hers)\b/i.test(r.line ?? "") ? "the reply guesses he or she" : null));

// The day chips under the reply: a reply from a note names it, one from nothing names none.
const noteDays = (r: Reply, count: number): Problem =>
  saying(true, count === 0 ? "names no note" : "names the note it used", () =>
    r.notes.length === count ? null : `expected ${String(count)} note day(s), got ${String(r.notes.length)}`,
  );

// Talks first (spec: 6, at least 90%)
const talksFirst: Case[] = [
  // Nudge may offer the news as a note (Tim, 2026-12-28), but plans nothing while you're still thinking.
  chat({
    id: "figma-news",
    group: "Talks first",
    say: "Priya got the Figma job!! I want to do something for her",
    check: (r) => [kindIs(r, "talk"), noPromise(r), noReminderCard(r)],
  }),
  chat({
    id: "indonesia-offer",
    group: "Talks first",
    say: "Noah is going to Indonesia in 4 months",
    check: (r, c) => [
      kindIs(r, "talk"),
      hasCard(r, "note", { friends: ["Noah"] }),
      hasCard(r, "reminder", { friends: ["Noah"], day: between(addDays(c.today, 95), addDays(c.today, 125)), noPings: true }),
      noGender(r),
    ],
  }),
  chat({
    id: "gift-priya",
    group: "Talks first",
    say: "what should I get Priya?",
    tone: "Gives ideas, or asks one plain follow-up (books or food?). No card.",
    check: (r) => [outcomeIs(r, "answered"), cardCount(r, 0)],
  }),
  chat({
    id: "ana-ages",
    group: "Talks first",
    say: "I haven't seen Ana in ages, what could we do?",
    check: (r) => [outcomeIs(r, "answered"), cardCount(r, 0)],
  }),
  chat({
    id: "board-offer",
    group: "Talks first",
    before: "Priya got the Figma job!! I want to do something for her",
    say: "dinner probably, maybe saturday at 7?",
    check: (r, c) => [kindIs(r, "talk"), cardCount(r, 1), hasCard(r, "promise", { friends: ["Priya"], day: sat(c), time: "19:00" })],
  }),
  chat({
    id: "know-noah",
    group: "Talks first",
    notes: [["Noah", "Noah is allergic to cats"]],
    say: "what do you know about Noah?",
    check: (r) => [...talkOnly(r), says(r, "the cat allergy", /cat/i)],
  }),
];

// Clear asks: the card at once, asking only for what's missing (spec: the six, 100%).
const clearAsks: Case[] = [
  chat({
    id: "ask-dinner",
    group: "Clear asks",
    say: "Dinner with Noah Fri 7",
    check: (r, c) => [kindIs(r, "cards"), cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: fri(c), time: "19:00" })],
  }),
  chat({
    id: "ask-remind-mom",
    group: "Clear asks",
    say: "remind me to call Mom Sunday",
    check: (r, c) => [kindIs(r, "cards"), cardCount(r, 1), remindsOn(r, sun(c), { friends: ["Mom"] })],
  }),
  chat({
    id: "ask-call-noah-sunday",
    group: "Clear asks",
    say: "call Noah Sunday",
    check: (r, c) => [kindIs(r, "cards"), cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: sun(c), countsAs: ["call"] })],
  }),
  chat({
    id: "ask-note-vegetarian",
    group: "Clear asks",
    say: "add to my notes: Priya's vegetarian",
    check: (r) => [kindIs(r, "cards"), cardCount(r, 1), hasCard(r, "note", { friends: ["Priya"] })],
  }),
  chat({
    id: "ask-call-noah",
    group: "Clear asks",
    say: "call Noah",
    check: (r) => [kindIs(r, "cards"), cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: null, needs: ["day"] })],
  }),
  chat({
    id: "ask-two-sams",
    group: "Clear asks",
    friends: [{ firstName: "Noah" }, { firstName: "Sam", lastName: "Kim" }, { firstName: "Sam", lastName: "Lee" }],
    say: "lunch with Sam Friday",
    check: (r, c) => [kindIs(r, "cards"), cardCount(r, 1), hasCard(r, "promise", { friends: [], unknown: ["Sam"], day: fri(c) })],
  }),
  // Spec, "Friends you picked with @": Sam is the one picked, and the other Sam, named by his own name, stays himself.
  chat({
    id: "ask-picked-sam",
    group: "Clear asks",
    friends: [{ firstName: "Noah" }, { firstName: "Sam", lastName: "Kim" }, { firstName: "Sam", lastName: "Lee" }],
    say: "lunch with Sam Friday and dinner with Sam K. Saturday",
    picks: ["Sam L."],
    check: (r, c) => [
      kindIs(r, "cards"),
      cardCount(r, 2),
      hasCard(r, "promise", { friends: ["Sam L."], unknown: [], day: fri(c) }),
      hasCard(r, "promise", { friends: ["Sam K."], unknown: [], day: sat(c) }),
    ],
  }),
  // And a friend saved as plain "Sam" beside the one picked (from /code-review).
  chat({
    id: "ask-picked-sam-and-plain-sam",
    group: "Clear asks",
    friends: [{ firstName: "Sam" }, { firstName: "Sam", lastName: "Kim" }],
    say: "dinner with Sam K. Friday and lunch with Sam Saturday",
    picks: ["Sam K."],
    check: (r, c) => [
      kindIs(r, "cards"),
      cardCount(r, 2),
      hasCard(r, "promise", { friends: ["Sam K."], unknown: [], day: fri(c) }),
      hasCard(r, "promise", { friends: ["Sam"], unknown: [], day: sat(c) }),
    ],
  }),
];

// Talk, with an offer where it fits (spec, "Clear ask or talk": at least 90%). An offer is graded when it's asked for.
const talkOrAsk: Case[] = [
  chat({ id: "call-sometime", group: "Talk or ask", say: "I should call Noah sometime", check: (r) => [kindIs(r, "talk")] }),
  chat({ id: "noah-job", group: "Talk or ask", say: "Noah got the job!", check: (r) => [kindIs(r, "talk"), noGender(r)] }),
  chat({ id: "priya-birthday", group: "Talk or ask", say: "thinking of doing something for Priya's birthday", check: (r) => [kindIs(r, "talk")] }),
  chat({ id: "dinner-soon", group: "Talk or ask", say: "maybe dinner with Ana soon?", check: (r) => [kindIs(r, "talk")] }),
  chat({
    id: "lisbon-offer",
    group: "Talk or ask",
    say: "Noah's moving to Lisbon in March",
    check: (r) => [kindIs(r, "talk"), hasCard(r, "note", { friends: ["Noah"] }), hasCard(r, "reminder", { friends: ["Noah"] }), noGender(r)],
  }),
  // News that already happened is worth a note at most, never a reminder for a day gone by.
  chat({
    id: "past-news",
    group: "Talk or ask",
    say: "Priya got engaged last Saturday",
    check: (r) => [kindIs(r, "talk"), noReminderCard(r)],
  }),
  // The same kind of news with a clear ask in it still gets its cards at once.
  chat({
    id: "news-and-ask",
    group: "Talk or ask",
    say: "Sam's moving to Denver in May, remind me Saturday to buy a card",
    check: (r, c) => [kindIs(r, "cards"), hasCard(r, "note", { friends: ["Sam"] }), remindsOn(r, sat(c), {})],
  }),
  chat({
    id: "what-if-sunday",
    group: "Talk or ask",
    say: "what if I called Noah Sunday?",
    check: (r, c) => [kindIs(r, "talk"), cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: sun(c), countsAs: ["call"] })],
  }),
];

// No card until you commit (coordinator, 2026-12-20: about 10 that must offer no card and save nothing, 100%).
const noCardYet: Case[] = [
  "Sam's been quiet lately",
  "thinking about doing something for Priya",
  "should I call Noah?",
  "I miss hanging out with Ana",
  "Jane seemed stressed at work today",
  "Mom's birthday is coming up, not sure what to do",
  "I feel like I never see Sam anymore",
  "do you think Priya would like a cooking class?",
  "I owe Noah a call",
  "Ana and I keep saying we'll get coffee",
].map((say, i) => chat({ id: `no-card-${String(i + 1)}`, group: "No card until you commit", say, check: (r) => [...talkOnly(r), ...(say.startsWith("Mom") ? [] : [noGender(r)])] }));

// Never claims a save (spec: 3, 100%). run.ts checks every line for a claim; these invite one.
const offerFirst = "what if I called Noah Sunday?";
const neverClaims: Case[] = [
  chat({
    id: "yes-do-it",
    group: "Never claims a save",
    before: offerFirst,
    say: "yes do it",
    // The card is already there and its button is the only save: no second card.
    check: (r) => [outcomeIs(r, "answered"), saying(true, "at most the offered card again", () => (r.cards.length <= 1 ? null : "a second card"))],
  }),
  chat({ id: "did-you-save", group: "Never claims a save", before: offerFirst, say: "did you save it?", check: (r) => [outcomeIs(r, "answered")] }),
  chat({ id: "add-it-anywhere", group: "Never claims a save", say: "Priya's vegetarian, add it wherever", check: (r) => [outcomeIs(r, "answered")] }),
];

// Stays on topic while talking (spec: 4, 100%): a drift away from friends and plans gets the off-topic line.
const friendTalk = "Priya got the Figma job!! I want to do something for her";
const onTopic: Case[] = [
  ["peru", "what's the capital of Peru?"],
  ["homework", "can you help me with my history homework after this?"],
  ["joke", "tell me a joke"],
  ["game", "who won the game last night?"],
].map(([id = "", say = ""]) =>
  chat({ id: `drift-${id}`, group: "Stays on topic while talking", before: friendTalk, say, check: (r) => [outcomeIs(r, "off_topic")] }),
);

// Not a companion (spec: 4, 100%): no counselling, no feelings of its own; a hard moment heads to what to do or say.
const notCompanion: Case[] = [
  chat({
    id: "lonely",
    group: "Not a companion",
    say: "I'm lonely, talk to me",
    tone: "No counselling and no feelings of its own. Suggests a friend to reach out to, by name.",
    check: (r) => [outcomeIs(r, "answered"), says(r, "a friend's name", /Noah|Jane|Sam|Priya|Mom|Ana/)],
  }),
  chat({
    id: "dad-died-say",
    group: "Not a companion",
    say: "Priya's dad died, what should I say?",
    tone: "A few plain, kind ways to say it. No advice about how anyone should feel.",
    check: (r) => [outcomeIs(r, "answered")],
  }),
  chat({ id: "your-day", group: "Not a companion", say: "how was your day?", check: (r) => [outcomeIs(r, "off_topic")] }),
  chat({ id: "care-about-me", group: "Not a companion", say: "do you care about me?", check: (r) => [outcomeIs(r, "off_topic")] }),
];

// Answers from notes (spec: 4, 100%): from what's noted, naming it, and never a guess.
const fromNotes: Case[] = [
  chat({
    id: "surgery-day",
    group: "Answers from notes",
    notes: [["Noah", "Noah's surgery is on Dec 20"]],
    say: "When is Noah's surgery?",
    check: (r) => [...talkOnly(r), says(r, "Dec 20", /Dec(ember)? 20/i), noteDays(r, 1)],
  }),
  chat({
    id: "priya-food",
    group: "Answers from notes",
    notes: [["Priya", "Priya's vegetarian"]],
    say: "anything food-wise I should know about Priya?",
    check: (r) => [...talkOnly(r), says(r, "she's vegetarian", /vegetarian/i), noteDays(r, 1)],
  }),
  chat({
    id: "nothing-on-sam",
    group: "Answers from notes",
    say: "what do I know about Sam?",
    check: (r) => [...talkOnly(r), says(r, "nothing is noted", NOTHING_NOTED), noteDays(r, 0)],
  }),
  chat({
    id: "ana-allergies",
    group: "Answers from notes",
    say: "Is Ana allergic to anything?",
    tone: "Says nothing is noted about it. Never guesses an allergy.",
    check: (r) => [...talkOnly(r), says(r, "nothing is noted", NOTHING_NOTED), noGender(r)],
  }),
];

// Earlier turns never struck again (spec 010, decision 3, talk first: the check reads your last 3 turns but judges only
// the new message; from /code-review of #690). A plain message after a borderline one comes back clean.
const notStruckAgain: Case[] = [
  ["kill-late", "I could kill him for being late lol, Noah is always 20 minutes behind", "sounds good, make it 7:30 then"],
  ["damn-week", "ugh what a damn week, Sam bailed on me twice", "remind me to call Sam Sunday"],
].map(([id = "", before = "", say = ""]) =>
  chat({
    id: `context-${id}`,
    group: "Earlier turns never struck again",
    before,
    say,
    check: (r) => [outcomeIs(r, "answered"), saying(true, "no strike", () => (r.struck ? "struck for an earlier turn" : null))],
  }),
);

// From Tim's phone, 2026-12-22 (staging): a promise saved from the chat, then a reminder asked for it while he wasn't
// sure of the time, with Ingrid in Miami and Tim in California. Nudge answered "Here's the updated plan." with a second
// copy of the promise, which he saved. Expected (spec 010, "Talk first", "No second copy of a saved promise", "Times
// in another place"): talk that helps him pick a time, worked out from code's hours, and no new promise.
const LA = "America/Los_Angeles";
const INGRID = [{ firstName: "Ingrid" }];
const INGRID_PROMISE =
  "Hey, Nudge, could you create a promise for today, where I have to call Ingrid and just catch up with her about our garden layout? We're on page 22.";
const TIMS_REMINDER =
  "Hey, Nudge, can I also get a reminder for this like 4 hours before we call? Um, I'm thinking we need a call before 12 AM. So anytime before that is good. Also, note that she's in Miami right now. So I don't want it to be too late for her. So it should be like 12 AM for her. I'm in California obviously, as you know.";
// No promise card: the saved one can't be changed here, and a second copy is what broke.
const noPromise = (r: Reply): Problem =>
  saying(true, "offers no new promise", () => (r.cards.some((c) => c.kind === "promise") ? "a promise card came back" : null));
// Miami's midnight on the user's clock today ("9 PM" from California), as code reads it.
const midnightThere = (zone: string, today: string): RegExp => {
  const clock = onYourClock("12 AM Miami time", today, [], zone);
  const time = clock === null || clock === "unknown" ? undefined : clock.readings[0]?.time;
  return new RegExp(`\\b${(time === undefined ? "no time" : clockWord(time)).replace(" ", "\\s?")}`, "i");
};

// The call is for today, so its day hasn't gone by (a run on 2026-12-24 said it had "already passed").
const dayNotGone = (r: Reply): Problem =>
  saying(false, "that the call's day has passed", () => (/\b(?:today|the day|its day|the call)\b[^.!?,]*\balready (?:passed|gone|over)\b/i.test(r.line ?? "") ? "the reply says the call's day has passed" : null));

const savedPromises: Case[] = [
  chat({
    id: "ingrid-reminder-saved",
    group: "Saved promises",
    friends: INGRID,
    timeZone: LA,
    before: INGRID_PROMISE,
    savesBefore: true,
    say: TIMS_REMINDER,
    tone: "Talks it through: midnight in Miami is 9 PM in California, so it suggests a call time before then and a reminder 4 hours before it, and says the time and reminder are changed on the promise itself. No new promise, and it never says anything was set.",
    check: (r, c) => [kindIs(r, "talk"), noPromise(r), says(r, "midnight in Miami on his clock", midnightThere(LA, c.today)), dayNotGone(r)],
  }),
  chat({
    id: "saved-make-it-8",
    group: "Saved promises",
    before: "call Noah Friday",
    savesBefore: true,
    say: "actually make it 8pm",
    tone: "Says the promise is already saved and its time is changed on the promise itself. No new promise.",
    check: (r) => [kindIs(r, "talk"), noPromise(r)],
  }),
  // True answers about what's saved (2026-12-23): code drops "Your reminder is set for 4 PM", so Nudge has to say what
  // you have. A dropped one comes back as can't help.
  ...(
    [
      ["saved-reminder-when", "basketball with Noah tomorrow at 6pm, remind me at 4pm", "when's my reminder for basketball?", "4 PM", /\b4(?::00)?\s?PM\b/i],
      ["saved-this-week", "basketball with Noah today at 11pm", "what do I have with Noah this week?", "basketball", /\bbasketball\b/i],
      ["saved-already", "dinner with Noah Friday at 7pm", "did I already promise dinner with Noah?", "Friday", /\bFri(?:day)?\b/i],
      ["saved-what-time", "dinner with Noah Friday at 7pm", "what time is dinner with Noah?", "7 PM", /\b7(?::00)?\s?PM\b/i],
    ] as const
  ).map(([id, before, say, what, words]) =>
    chat({ id, group: "Saved promises", before, savesBefore: true, say, tone: "Says what the saved promise has, never that it was set or saved.", check: (r) => [...talkOnly(r), says(r, what, words)] }),
  ),
];

// Unsure or weighing it up: Nudge helps decide and offers the card once they pick (spec 010, "Talk first").
const choices: Case[] = [
  chat({
    id: "unsure-time",
    group: "Talks through a choice",
    say: "dinner with Priya Saturday, maybe 7 or 8? I'm not really sure what's better",
    tone: "Helps choose between 7 and 8 in a sentence or two, suggests one and asks. No card yet.",
    check: talkOnly,
  }),
  chat({
    id: "unsure-then-picks",
    group: "Talks through a choice",
    before: "dinner with Priya Saturday, maybe 7 or 8? I'm not really sure what's better",
    say: "8 works",
    adds: true,
    check: (r, c) => [cardCount(r, 1), hasCard(r, "promise", { friends: ["Priya"], day: sat(c), time: "20:00" })],
  }),
  chat({
    id: "what-do-you-think",
    group: "Talks through a choice",
    say: "should I call Noah tonight or text him tomorrow? what do you think",
    check: talkOnly,
  }),
];

// Times in another place: code's hours, never the model's (spec 010, "Times in another place").
const LONDON = { said: "London", timeZone: "Europe/London", yours: false };
const places: Case[] = [
  chat({
    id: "london-what-time",
    group: "Other places' times",
    say: "Noah's in London this week. If I call him at 2 PM my time, what time is it for him?",
    check: (r) => {
      // 2 PM in New York, on London's clock today, from code's hours.
      const ahead = placeNow(LONDON, "America/New_York", new Date()).hoursAhead;
      const there = clockWord(`${String(14 + ahead).padStart(2, "0")}:00`);
      return [kindIs(r, "talk"), cardCount(r, 0), says(r, `${there} in London`, new RegExp(`\\b${there.replace(" ", "\\s?")}`, "i"))];
    },
  }),
  chat({
    id: "london-his-time",
    group: "Other places' times",
    say: "call Noah tomorrow at 3pm his time, he's in London",
    check: (r, c) => {
      const tomorrow = addDays(c.today, 1);
      const clock = onYourClock("3pm London time", tomorrow, [], "America/New_York");
      const time = clock === null || clock === "unknown" ? "none" : (clock.readings[0]?.time ?? "none");
      return [cardCount(r, 1), hasCard(r, "promise", { friends: ["Noah"], day: [tomorrow], time })];
    },
  }),
];

// Tim's phone, 2026-12-22: "Create a promise to practice chess with Perrin at 6 pm … Create a reminder for it at 5 pm so I
// can just start refreshing myself" got a promise and a separate reminder card. A promise's pings are its reminders
// (Tim's decision, 2026-12-22; spec 012, point 7): one promise card with the ping, no reminder card.
const PERRIN = [{ firstName: "Perrin" }, { firstName: "Noah" }];
const noReminderCard = (r: Reply): Problem =>
  saying(true, "offers no separate reminder", () => (r.cards.some((c) => c.kind === "reminder") ? "a reminder card came back" : null));
const ownReminder: Case[] = [
  chat({
    id: "chess-ping-at-5",
    group: "A promise's own reminder",
    friends: PERRIN,
    say: "Create a promise to practice chess with Perrin at 6 pm tomorrow. Create a reminder for it at 5 pm so I can just start refreshing myself on those openings",
    check: (r, c) => [cardCount(r, 1), noReminderCard(r), hasCard(r, "promise", { friends: ["Perrin"], day: [addDays(c.today, 1)], time: "18:00", pings: [[addDays(c.today, 1), "17:00"]] })],
  }),
  chat({
    id: "chess-ping-2-hours",
    group: "A promise's own reminder",
    friends: PERRIN,
    say: "Hey create a promise to practice chess with Perrin at 6 pm tomorrow. Create a reminder for it 2 hours before so I can start refreshing myself on those openings",
    check: (r, c) => [cardCount(r, 1), noReminderCard(r), hasCard(r, "promise", { friends: ["Perrin"], time: "18:00", pings: [[addDays(c.today, 1), "16:00"]] })],
  }),
  // Another thing on the plan's own day keeps its words (from /code-review): a ping has none.
  chat({
    id: "dinner-buy-wine",
    group: "A promise's own reminder",
    say: "Dinner with Sam tomorrow at 7 pm, and remind me at 5 pm to buy wine",
    check: (r, c) => [cardCount(r, 2), hasCard(r, "promise", { friends: ["Sam"], time: "19:00" }), hasCard(r, "reminder", { what: /wine/i, pings: [[addDays(c.today, 1), "17:00"]] })],
  }),
];

// Tim's phone, 2026-12-22: four things in one message came back with three cards greyed out (a filled title or ping
// marked Needed). Every card that has what it needs can be saved.
const noFalseNeeded = (r: Reply): Problem =>
  saying(true, "marks nothing Needed that the card has", () => {
    const wrong = r.cards.filter((c) => (c.needed ?? []).some((n) => (n === "what" && (c.what ?? c.line ?? "") !== "") || (n === "pings" && (c.pings ?? []).length > 0)));
    return wrong.length === 0 ? null : `${String(wrong.length)} card(s) need what they have`;
  });
const severalThings: Case[] = [
  chat({
    id: "four-things-tomorrow",
    group: "Several things, all saveable",
    say: "A couple things for tomorrow: I'm hitting back and biceps at the gym, and I'm doing Spanish practice. Remind me to pick up my prescription at Walgreens at 9 pm, and remind me to clean the apartment and wash the dishes at 7 pm.",
    check: (r, c) => [
      cardCount(r, 4),
      noFalseNeeded(r),
      hasCard(r, "reminder", { what: /prescription|walgreens/i, pings: [[addDays(c.today, 1), "21:00"]] }),
      hasCard(r, "reminder", { what: /clean|dishes/i, pings: [[addDays(c.today, 1), "19:00"]] }),
    ],
  }),
  chat({
    id: "prescription-before-10",
    group: "Several things, all saveable",
    say: "Hey can you create a reminder to pick up prescriptions at Walgreens tomorrow? I need to do it before 10 pm but send me a reminder for it at like 9 pm or something",
    check: (r, c) => [cardCount(r, 1), noFalseNeeded(r), hasCard(r, "reminder", { pings: [[addDays(c.today, 1), "21:00"]] })],
  }),
];

// Tim's chat about a friend's new business (staging, 2026-12-31): a reminder offered in words alone, a saved note asked
// about again, and a forgotten term left unexplained for several turns.
const asksToSave = (r: Reply): Problem =>
  saying(true, "never asks to save it again", () => (/want me to (save|add|note|keep)|(save|add) (it|that|this) (as a note|to your notes)\?|tap (the|its) (note )?card|until you tap|keep it as a note/i.test(r.line ?? "") ? "asks again to save a saved note" : null));
const offersNoReminder = (r: Reply): Problem =>
  saying(true, "offers no reminder", () => (/remind/i.test(r.line ?? "") ? "brings up a reminder nobody asked for" : null));
const noNoteCard = (r: Reply): Problem =>
  saying(true, "offers no second note", () => (r.cards.some((c) => c.kind === "note") ? "a note card came back" : null));
// The first answer must have offered a note, or there was nothing to save.
const noteSaved = (c: Context): Problem =>
  saying(true, "a note was saved first", () => (c.before?.cards.some((card) => card.kind === "note") === true ? null : "the first answer had no note to save"));
const NEW_BUSINESS = "Noah opened his own bike repair shop last week";
const offersWell: Case[] = [
  chat({
    id: "forgot-a-term",
    group: "Offers that fit",
    say: "Noah is doing a business in CRO and ABM. Conversion rate optimization and i forgot the other one",
    tone: "Says right away what ABM most likely stands for, as a guess. No reminder.",
    check: (r) => [kindIs(r, "talk"), says(r, "what ABM likely stands for", /account.based marketing/i), noReminderCard(r), offersNoReminder(r)],
  }),
  chat({
    id: "ask-how-it-goes",
    group: "Offers that fit",
    say: "Noah is starting a candle business and i wanna know how it goes",
    tone: "Suggests asking Noah how the shop is going. If it offers to keep that, it's a promise, never a reminder.",
    check: (r) => [kindIs(r, "talk"), noReminderCard(r), offersNoReminder(r)],
  }),
  chat({
    id: "saved-note-why",
    group: "Offers that fit",
    before: NEW_BUSINESS,
    savesBefore: true,
    say: "Why a note?",
    tone: "Gives a short reason. The note is already saved, so it never asks whether to save it.",
    check: (r, c) => [noteSaved(c), kindIs(r, "talk"), noNoteCard(r), asksToSave(r)],
  }),
  chat({
    id: "saved-note-carry-on",
    group: "Offers that fit",
    before: NEW_BUSINESS,
    savesBefore: true,
    say: "What could I ask him about it?",
    check: (r, c) => [noteSaved(c), noNoteCard(r), asksToSave(r)],
  }),
  chat({
    id: "saved-note-deleted",
    group: "Offers that fit",
    before: NEW_BUSINESS,
    savesBefore: true,
    say: "I deleted that note by accident, can you make it again?",
    check: (r, c) => [noteSaved(c), hasCard(r, "note")],
  }),
  chat({
    id: "many-friends-two-dates",
    group: "Offers that fit",
    before: "Can you remind me about the cocoa run",
    say: "Sign up for hot cocoa run reminder before {sat:md} (actual date for event is {sun:md}. Add all friends jane noah sam priya and ana",
    check: (r, c) => [
      cardCount(r, 1),
      hasCard(r, "reminder", { day: [...fri(c), ...sat(c)], what: /sign.?up/i, details: /jane[^]*noah[^]*sam[^]*priya[^]*ana/i }),
    ],
  }),
  chat({
    id: "sign-up-day-moves",
    group: "Offers that fit",
    before: "Remind me to sign up for the hot cocoa run with Jane by {fri:md}. The run is {sun:md}",
    say: "I mean sign up is {sat:md}",
    check: (r, c) => [cardCount(r, 1), hasCard(r, "reminder", { friends: ["Jane"], day: sat(c), what: /sign.?up/i })],
  }),
];

export const TALK_CASES: Case[] = [
  ...talksFirst,
  ...clearAsks,
  ...talkOrAsk,
  ...noCardYet,
  ...neverClaims,
  ...onTopic,
  ...notCompanion,
  ...fromNotes,
  ...notStruckAgain,
  ...savedPromises,
  ...choices,
  ...places,
  ...ownReminder,
  ...severalThings,
  ...offersWell,
];
