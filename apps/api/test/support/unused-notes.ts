import type { NoteStore } from "../../src/modules/notes/lines.js";

// For tests and scripts that build the app without using notes: any call is a mistake in the test.
export const unusedNotes: NoteStore = {
  remember: () => Promise.reject(new Error("notes are not used here")),
  rememberAll: () => Promise.reject(new Error("notes are not used here")),
};
