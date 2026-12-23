// The chat's find_notes look-up (specs/010-nudge-agent/tools.md): every friend with a note line that has one of the
// words, how many of their lines do, and the best of them as quotes.
import { withoutNames } from "../../rules/friend-names.js";
import { type FoundLine, searchLines } from "../notes/for-ai.js";
import { reachOf } from "../notes/knows.js";
import type { Db } from "../notes/pages.js";
import type { Lookup } from "./lookups.js";
import type { LookupResult } from "./run-lookup.js";
import { dateSent, shareWords } from "./saved-notes.js";
import { labelOf, type SentSoFar } from "./sent-so-far.js";

const QUOTES_EACH = 2;
const QUOTES_ONE_FRIEND = 20;
// So one message can't send a huge result: past it, friends still come by name and count.
const QUOTES_MOST = 100;
const QUOTE_CHARS = 200;

export async function findNotes(db: Db, userId: string, today: string, lookup: Extract<Lookup, { name: "find_notes" }>, sent: SentSoFar): Promise<LookupResult> {
  // The named friends' own names say nothing about which of their lines to find. With no other word, their newest.
  const names = sent.friends.filter((f) => lookup.friendIds.includes(f.id)).map((f) => f.shortName);
  const words = names.length === 0 ? lookup.words : lookup.words.map((said) => withoutNames(said, names)).filter((said) => said !== "");
  const lines = await searchLines(db, userId, { ...lookup, words }, today);
  const byFriend = new Map<string, { friend: FoundLine["friend"]; lines: FoundLine[] }>();
  for (const line of lines) {
    const theirs = byFriend.get(line.friend.id);
    if (theirs === undefined) byFriend.set(line.friend.id, { friend: line.friend, lines: [line] });
    else theirs.lines.push(line);
  }
  const most = lookup.friendIds.length === 1 ? QUOTES_ONE_FRIEND : QUOTES_EACH;
  let left = QUOTES_MOST;
  const leftOut = { friends: 0, lines: 0 };
  const friends = [...byFriend.values()]
    .sort((a, b) => b.lines.length - a.lines.length || a.friend.firstName.localeCompare(b.friend.firstName))
    .map((theirs) => {
      const quoted = theirs.lines.slice(0, most);
      const fits = quoted.length <= left;
      if (fits) left -= quoted.length;
      else {
        left = 0;
        leftOut.friends += 1;
        leftOut.lines += theirs.lines.length;
      }
      return {
        friend: labelOf(sent, theirs.friend),
        name: sent.masked(theirs.friend.shortName),
        found: theirs.lines.length,
        lines: fits ? quoted.map((line) => quote(line, today, sent)) : [],
      };
    });
  const found = new Set(lines.map((line) => line.lineId)).size;
  return {
    result: {
      searched: words,
      friends: lookup.friendIds.length === 0 ? "all" : sent.friends.filter((f) => lookup.friendIds.includes(f.id)).map((f) => f.ref),
      ...(lookup.when === null ? {} : { written: lookup.when }),
      matched: { friends: friends.length, lines: found },
      byFriend: friends,
      leftOut,
    },
    found,
  };
}

// One line as Claude reads it, numbered on from the notes already sent. Masked before it's cut, so half a phone number
// never goes.
function quote(line: FoundLine, today: string, sent: SentSoFar): object {
  const { written, fact } = line;
  const reach = reachOf(line, line.friend.id, today);
  const on = fact ? null : line.on;
  sent.notes.push({ written, text: line.text, on, fact, reach, friendId: line.friend.id });
  const said = cut(sent.masked(line.text));
  return { note: sent.notes.length, written, ...(fact ? { fact: said } : { text: said, on: null, ...dateSent(on) }), share: shareWords(reach, sent.masked(line.friend.shortName)) };
}

// At most 200 characters, cut after a whole word (or, with no space to cut at, between two characters).
function cut(text: string): string {
  const letters = Array.from(text);
  if (letters.length <= QUOTE_CHARS) return text;
  const start = letters.slice(0, QUOTE_CHARS).join("");
  const whole = /\s/.test(letters[QUOTE_CHARS] ?? "") ? start : start.replace(/\s+\S*$/, "");
  return `${whole.trimEnd()}…`;
}
