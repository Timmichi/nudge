// What Claude has been sent for one message (specs/010-nudge-agent, "The chat looks things up"), so what a look-up finds
// carries on from it: the same friend keeps their label, and note numbers never repeat.
import type { LabelledFriend } from "./lookups.js";
import type { ChatNote } from "./tell.js";

// What Claude has been sent for this message, which a look-up's result carries on from.
export interface SentSoFar {
  // The friends by label; one a look-up finds who wasn't on the list joins with the next label.
  friends: (LabelledFriend & { shortName: string })[];
  // Every note by its number, from 1: `null` for one with no line behind it (a pattern).
  notes: (ChatNote | null)[];
  // Text with its phone numbers and emails out, the same marker each time.
  masked(text: string): string;
}

// The label a friend goes by, the next one ("f21") if they weren't sent yet.
export function labelOf(sent: SentSoFar, friend: { id: string; shortName: string }): string {
  const known = sent.friends.find((f) => f.id === friend.id);
  if (known !== undefined) return known.ref;
  const ref = `f${String(sent.friends.length + 1)}`;
  sent.friends.push({ ref, id: friend.id, shortName: friend.shortName });
  return ref;
}
