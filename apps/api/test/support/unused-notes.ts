import type { NoteStore } from "../../src/modules/notes/lines.js";
import type { PageStore } from "../../src/modules/notes/pages.js";
import type { PageSaver } from "../../src/modules/notes/save-page.js";

// For tests and scripts that build the app without using notes: any call is a mistake in the test.
export const unusedNotes: NoteStore & PageStore & PageSaver = {
  remember: () => Promise.reject(new Error("notes are not used here")),
  rememberAll: () => Promise.reject(new Error("notes are not used here")),
  pages: () => Promise.reject(new Error("notes are not used here")),
  page: () => Promise.reject(new Error("notes are not used here")),
  savePage: () => Promise.reject(new Error("notes are not used here")),
};
