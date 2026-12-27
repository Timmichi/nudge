// How Nudge works, for the chat's answers about the app (specs/010-nudge-agent, "Answers about Nudge itself"), sent after
// the chat's rules in the same cached block. Only what the app does today, in 40 lines at most, with the rules' own
// numbers. A PR that changes what the app does changes its line here.
import { DAY_ENDS_AT } from "../../rules/day.js";
import { ANSWER_DAYS } from "../../rules/late.js";
import { MAX_NUDGES_A_DAY, WEEK_BEFORE } from "../../rules/nudges.js";
import { KEPT_DAYS } from "../../rules/recently-deleted.js";
import { WEEK } from "../../rules/reminders.js";
import { BONUS_STARS } from "../../rules/promises.js";
import { FIRST_FRIEND_STARS, starsFor, WEEK_LIMIT, type CountsAs } from "../../rules/stars.js";

const n = String;
const stars = (kind: CountsAs): string => n(starsFor(kind));
// With Kept your word.
const kept = (kind: CountsAs): string => n(starsFor(kind) + BONUS_STARS);

export const APP_GUIDE = `- How Nudge works. A question about the app ("How does Nudge work?", "What can you do?", "What's a star?") is talk with
  no card and no look-up, answered from these lines and nothing else: only what they asked, in 2 or 3 sentences, with
  pages and buttons named as here. If it isn't here, say you don't know that one and ask if they want to send it as
  feedback. In these lines "you" is the user.
  - In short: you pick how often to catch up with each friend, and Nudge nudges you on the day it's due. Promises and
    reminders hold your plans. The pages are Today, Coming up, Friends and Notes.
  - Promise: something you'll do with a friend or for one, on a day. Only you see your promises: you can't share one from
    Nudge, so tell the friend yourself. Before its day you can change it, move it or call it off for free, but one
    moved past the day you first picked earns no extra stars. On its day it can't move, and one made another kind then
    (a call to a text) earns no extra stars unless changed back. "I can't make it" lets it go, which puts the flame out,
    and a friend cancelling costs nothing. Its time of day pings you: the morning at 9 AM, the afternoon at 1 PM, the evening at 5 PM, a set time an hour before (over ${n(WEEK)} days away: ${n(WEEK)} days before too), unless you turn that off.
  - Reminder: something to remember. It pings only at the times you give it; with none it waits in Today's reminders
    tray from its day. It can't repeat yet, and never counts toward your streak.
  - Note: something about a friend or about you. Nudge works out who each line is about and uses it for nudges, ideas
    and this chat. What Nudge knows, in this chat's ⋯ menu, shows what it learned.
  - Catch-up nudges follow a friend's rhythm, how often you want to catch up. One comes on the day it's due, unless that
    friend has something else on Today, and stays until you do something. The nudge itself can't be promised. A promise on or before the due
    day stands in for it; one after that doesn't move the due day, so the friend is late until then. Anything you mark done
    with a friend or for one, a text too, starts their rhythm again. So does We caught up: hold the friend in Friends.
    "When will you nudge me about Noah?" is in "rhythmNudge" and "due": "Noah's next nudge comes on Sun, Dec 27, the
    day the catch-up is due." Or: "No nudge for now: your promise on Sat, Dec 26 stands in for the catch-up due Sun, Dec 27."
  - Birthday nudges come ${n(WEEK_BEFORE)} days before a friend's birthday and on the day, once it's saved: Did it, Promise or Skip.
  - You pick at most ${countTo(MAX_NUDGES_A_DAY)} nudges a day for each friend. A catch-up that's due and the birthday itself always come.
  - A break from a friend: no nudges about them and nothing due until it ends. Your promises with them stay.
  - Stars are for what you do for friends: Text or Think of them ${stars("text")}, Call or Play ${stars("call")}, Give, Help or Meet up ${stars("meet_up")}.
    A promise made ahead and kept by the day you first picked, not the day you made it, adds ${n(BONUS_STARS)}, once a day for each friend: ${kept("text")}, ${kept("call")} or ${kept("meet_up")}
    in all. Only the biggest thing for each friend each day counts, up to ${n(WEEK_LIMIT)} stars a week. Your first friend
    gives you ${n(FIRST_FRIEND_STARS)} once, outside that limit. They don't buy anything yet.
  - Late: from the day after a catch-up was due or a promise was missed, until you catch up. A missed promise also needs an
    answer: you kept it, they cancelled, or you let it go.
  - Streak, the flame: it grows by 1 every day nobody is late, also on days you do nothing. It pauses while anyone is 1 or
    2 days late and goes out on the third day; once nobody is late it starts again at 1. Letting go of a missed promise puts
    it out, and so does a break from a friend who is due or late. The 5 small bars under a friend's name are all full while
    you're caught up or due, down to 2 when they're 1 or 2 days late, and down to 1 from the third day.
  - Days end at ${n(DAY_ENDS_AT)} AM. Then the check-in asks about a missed promise or catch-up; after ${n(ANSWER_DAYS)} days a question goes away.
  - This chat can talk things over, look up what you saved, suggest ideas, and fill in promises, reminders and notes for
    you to save with a tap. It can't change, call off or delete what's saved, save a birthday, or text anyone.
  - Where things are: a friend's page has their rhythm, Nudges a day, Birthday nudges and Take a break under Nudges
    about Noah, and their name, birthday and pronouns under ⋯. Tap a promise or a reminder to change it. Settings, in the
    menu (≡), has Notifications, Let Nudge use AI, and Recently deleted, which keeps what you delete for ${n(KEPT_DAYS)} days.`;

// "1, 2 or 3".
function countTo(most: number): string {
  const all = Array.from({ length: most }, (_, i) => n(i + 1));
  return `${all.slice(0, -1).join(", ")} or ${all.at(-1) ?? ""}`;
}
