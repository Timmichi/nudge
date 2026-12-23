import { describe, expect, it } from "vitest";
import { onYourClock, placeNow, placesIn, withoutTimeLine } from "./places.js";

// specs/010-nudge-agent, "Times in another place". The worked example is Tim's (staging, 2026-12-22): he's in
// California, Rachel is in Philly, and he wants the call "before 12 AM for her". Philadelphia is 3 hours ahead of Los
// Angeles all year (both change their clocks on the same days).
const LA = "America/Los_Angeles";
const NY = "America/New_York";
const philly = { said: "Philly", timeZone: NY, yours: false };

describe("places named in a message", () => {
  // Break: a place missed, so the model is left to do the sums; or a common word read as a place.
  it("are found by the words people use, each once", () => {
    expect(placesIn("Also, note that she's in Philly right now. I'm in California obviously")).toEqual([
      { said: "Philly", timeZone: NY, yours: false },
      { said: "California", timeZone: LA, yours: true },
    ]);
    expect(placesIn("sam's in nyc, leo's in Boston, then NYC again").map((p) => p.said)).toEqual(["nyc", "Boston"]);
    expect(placesIn("New England").map((p) => p.timeZone)).toEqual([NY]);
    expect(placesIn("dinner in Little Italy")).toEqual([]);
    expect(placesIn("la la land, a jersey, Central Park, et cetera")).toEqual([]);
  });

  // From /code-review. Break: a friend's name, Connecticut, physical therapy or Portland, Maine read as a time zone.
  it("leave out friends' names and words that are often something else", () => {
    expect(placesIn("Call Charlotte, she's in London", ["Charlotte"])).toEqual([{ said: "London", timeZone: "Europe/London", yours: false }]);
    expect(placesIn("Mom's in CT, and I have PT at 5 in Portland")).toEqual([]);
  });

  // From /code-review. Break: your own trip or home read as where your friend is; or a zone you both named kept once, so
  // hers is lost.
  it("know which are yours", () => {
    for (const text of ["I'm visiting Chicago", "I'll be in Chicago", "we live in Chicago", "I'm flying to Chicago", "my trip to Chicago", "I land in Chicago", "it's cold here in Chicago"])
      expect(placesIn(text), text).toEqual([{ said: "Chicago", timeZone: "America/Chicago", yours: true }]);
    expect(placesIn("I'm in Boston and she's in Philly").map((p) => [p.said, p.yours])).toEqual([["Boston", true], ["Philly", false]]);
    expect(placesIn("Noah's in London and I'm flying to London").map((p) => p.yours)).toEqual([false, true]);
  });

  // From /code-review. Break: a place you left read as where you are, so 8 PM there is kept as 8 PM on your clock.
  it("leave out one you come from or just left", () => {
    for (const text of ["I'm from Chicago", "I'm back from Chicago", "I just got back from Chicago", "my flight from Chicago"]) expect(placesIn(text), text).toEqual([]);
    const said = placesIn("I got back from London yesterday, call Emma tomorrow at 8pm London time");
    expect(onYourClock("8pm London time", "2026-12-24", [said], NY)).toMatchObject({ readings: [{ day: "2026-12-24", time: "15:00" }] });
  });

  // Break: the hours worked out from the zones' names, or in the wrong direction.
  it("come with the time there and how far ahead it is, worked out by code", () => {
    // Tue Dec 22 2026, 11:15 AM in California.
    expect(placeNow(philly, LA, new Date("2026-12-22T19:15:00Z"))).toEqual({ ...philly, now: "14:15", hoursAhead: 3 });
    expect(placeNow({ said: "Hawaii", timeZone: "Pacific/Honolulu", yours: false }, LA, new Date("2026-12-22T19:15:00Z"))).toMatchObject({ hoursAhead: -2 });
  });

  // From /code-review. Break: a plan after the clocks change told with today's hours. In 2027 the US changes on Sun Mar
  // 14 and the UK on Sun Mar 28.
  it("come with the days the hours change", () => {
    const london = { said: "London", timeZone: "Europe/London", yours: false };
    expect(placeNow(london, LA, new Date("2027-03-01T20:00:00Z"))).toMatchObject({
      hoursAhead: 8,
      changes: [{ from: "2027-03-14", hoursAhead: 7 }, { from: "2027-03-28", hoursAhead: 8 }],
    });
  });
});

describe("a time on another place's clock", () => {
  const tuesday = "2026-12-22";
  const boston = { said: "Boston", timeZone: NY, yours: false };
  const london = { said: "London", timeZone: "Europe/London", yours: false };
  const read = (said: string, nearest = [[philly]], day: string | null = tuesday, zone = LA) => onYourClock(said, day, nearest, zone, ["Rachel", "James"]);
  const at = (...times: string[]) => ({ readings: times.map((time) => ({ day: tuesday, time })), guessed: false });

  // Break: the model's own sum kept on a card ("12 AM her time" read as 9 PM or 3 AM by guesswork).
  it("is put on your clock by code", () => {
    // Midnight at the end of Tuesday in Philly is 9 PM Tuesday in California.
    for (const said of ["12 AM her time", "midnight for her", "12 AM Rachel's time", "12 AM for Rachel", "her 12 AM", "12 AM there", "12 AM James' time"])
      expect(read(said), said).toEqual(at("21:00"));
    for (const said of ["10pm Philly time", "10 PM in Philly", "10 PM ET", "10pm eastern", "10 PM for her in Philly", "10pm Philly time for her"])
      expect(read(said, []), said).toEqual(at("19:00"));
    expect(read("8 PM CT", [])).toEqual(at("18:00"));
    // "10" with no am or pm: both readings, as for your own clock.
    expect(read("10 Philly time", [])).toEqual(at("07:00", "19:00"));
  });

  // From /code-review. Break: the words around a time losing it, or the guess shown as said.
  it("is a guess with words around it", () => {
    expect(read("after 8 PM her time")).toEqual({ ...at("17:00"), guessed: true });
    expect(read("any time before like 12 AM for her")).toEqual({ ...at("21:00"), guessed: true });
  });

  // From /code-review. Break: a time that lands on another of your days put on the day said.
  it("comes with the day it lands on for you", () => {
    expect(read("9 AM Tokyo time", [])).toEqual({ readings: [{ day: "2026-12-21", time: "16:00" }], guessed: false });
    // 10 PM in Los Angeles is 1 AM in Philly, still your Tuesday (your day runs until 3 AM).
    expect(read("10 PM in LA", [], tuesday, NY)).toEqual(at("01:00"));
  });

  // Break: "her time" read from an old trip or two places at random; or lost because she's in your own zone.
  it("reads her time from the nearest place that isn't yours", () => {
    expect(read("10 PM her time", [[], [philly], [london]])).toEqual(at("19:00"));
    expect(read("10 PM her time", [[philly, london]])).toBe("unknown");
    expect(read("10 PM her time", [[]])).toBe("unknown");
    expect(read("9 PM his time", [[{ ...boston, yours: true }]])).toBe("unknown");
    // You're in New York: Sam's in NYC and Rachel's in London, so "his" could be either.
    expect(read("9 PM his time", [[boston, london]], tuesday, NY)).toBe("unknown");
    // You're both on the East Coast: her clock is yours, on any day.
    expect(read("9 PM her time", [[philly]], null, NY)).toEqual({ readings: [{ day: null, time: "21:00" }], guessed: false });
    expect(read("9 PM her time", [[philly]], null)).toBe("unknown");
    expect(read("10 PM Bali time")).toBe("unknown");
  });

  // From /code-review. Break: dinner on your own trip moved to the clock your phone is on today.
  it("stays as said where you'll be yourself", () => {
    expect(read("7 PM Boston time", [[{ ...boston, yours: true }]])).toEqual(at("19:00"));
    expect(read("7 PM Boston time", [[{ ...boston, yours: true }, philly]])).toEqual(at("16:00"));
    // From /code-review. Break: "Chicago time" in the same message, or an old note, moving it.
    const said = placesIn("I'll be in Boston Friday, dinner with Sam at 7 PM Boston time");
    expect(read("7 PM Boston time", [said, [], [boston]])).toEqual(at("19:00"));
  });

  // From /code-review. Break: a time set later leaves "Time: 10 PM her time" in Details; or a line of yours cut.
  it("comes out of Details once it's no longer needed", () => {
    expect(withoutTimeLine("Luke 23.\nTime: 10 PM her time", [])).toBe("Luke 23.");
    expect(withoutTimeLine("Luke 23.\nTime: 7 at the park", [])).toBe("Luke 23.\nTime: 7 at the park");
  });

  // Break: every time with words after it read as on another clock.
  it("is none when the words are on your own clock", () => {
    for (const said of ["8pm", "7 at the park", "after 7", "8pm my time", "7 for dinner", "7 PM dinner time", "7, the usual time", "7 at Grand Central", "7 at Little Italy"]) expect(read(said), said).toBeNull();
    // The chat names no place, though her notes have an old one: "there" is where the plan is.
    for (const said of ["7 there", "8pm for Rachel"]) expect(read(said, [[], [], [london]]), said).toBeNull();
  });
});
