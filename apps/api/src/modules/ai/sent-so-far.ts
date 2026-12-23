// What Claude has been sent for one message (specs/010-nudge-agent, "The chat looks things up"), so what a look-up finds
// carries on from it: the same friend keeps their label, and note numbers never repeat.
import type { LabelledFriend } from "./lookups.js";
import type { ChatNote } from "./tell.js";

// A note as sent, and the friend it was sent for ("" for your own), who may be the one a text drafted with it can reach.
export type SentNote = ChatNote & { friendId: string };

export interface SentSoFar {
  // The friends by label; one a look-up finds who wasn't on the list joins with the next label.
  friends: (LabelledFriend & { shortName: string })[];
  // Every note by its number, from 1.
  notes: SentNote[];
  // The friends the look-ups gave back: a card may be for one of them, though no one in the chat has named them.
  found: Set<string>;
  // Your promises ("p1") and reminders ("r1") by their ids, so the same one keeps its label.
  refs: Map<string, string>;
  // Text with its phone numbers and emails out, the same marker each time.
  masked(text: string): string;
}

// What a message starts with, before any look-up: its friends list and its notes, numbered as they went.
export const sentSoFar = (friends: SentSoFar["friends"], notes: SentNote[], masked: SentSoFar["masked"]): SentSoFar => ({
  friends: [...friends],
  notes: [...notes],
  found: new Set(),
  refs: new Map(),
  masked,
});

// The label a friend goes by, the next one ("f21") if they weren't sent yet.
export function labelOf(sent: SentSoFar, friend: { id: string; shortName: string }): string {
  sent.found.add(friend.id);
  const known = sent.friends.find((f) => f.id === friend.id);
  if (known !== undefined) return known.ref;
  const ref = `f${String(sent.friends.length + 1)}`;
  sent.friends.push({ ref, id: friend.id, shortName: friend.shortName });
  return ref;
}

// The label a promise or reminder goes by, the next one of its kind if it wasn't sent yet.
export function refOf(sent: SentSoFar, kind: "p" | "r", id: string): string {
  const known = sent.refs.get(id);
  if (known !== undefined) return known;
  const ref = `${kind}${String([...sent.refs.values()].filter((r) => r.startsWith(kind)).length + 1)}`;
  sent.refs.set(id, ref);
  return ref;
}
