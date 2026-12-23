import type { NoteBin } from "../../src/modules/notes/deleted.js";
import type { LineChanger } from "../../src/modules/notes/line-change.js";
import type { LineFinder } from "../../src/modules/notes/find.js";
import type { CloseFinder } from "../../src/modules/notes/find-close.js";
import type { KnowsStore } from "../../src/modules/notes/knows.js";
import type { NoteList } from "../../src/modules/notes/list.js";
import type { NoteStore } from "../../src/modules/notes/lines.js";
import type { PageStore } from "../../src/modules/notes/pages.js";
import type { PageSaver } from "../../src/modules/notes/save-page.js";

// For tests and scripts that build the app without using notes: any call is a mistake in the test.
export const unusedNotes: NoteStore & PageStore & PageSaver & NoteBin & NoteList & LineChanger & LineFinder & CloseFinder & KnowsStore = {
  remember: () => Promise.reject(new Error("notes are not used here")),
  rememberAll: () => Promise.reject(new Error("notes are not used here")),
  pages: () => Promise.reject(new Error("notes are not used here")),
  page: () => Promise.reject(new Error("notes are not used here")),
  savePage: () => Promise.reject(new Error("notes are not used here")),
  deleteNote: () => Promise.reject(new Error("notes are not used here")),
  restoreNote: () => Promise.reject(new Error("notes are not used here")),
  deleteNoteNow: () => Promise.reject(new Error("notes are not used here")),
  deletedNotes: () => Promise.reject(new Error("notes are not used here")),
  saveNote: () => Promise.reject(new Error("notes are not used here")),
  binNote: () => Promise.reject(new Error("notes are not used here")),
  unbinNote: () => Promise.reject(new Error("notes are not used here")),
  wipeNote: () => Promise.reject(new Error("notes are not used here")),
  noteList: () => Promise.reject(new Error("notes are not used here")),
  oneNote: () => Promise.reject(new Error("notes are not used here")),
  changeLine: () => Promise.reject(new Error("notes are not used here")),
  search: () => Promise.reject(new Error("notes are not used here")),
  closeLines: () => Promise.reject(new Error("notes are not used here")),
  friendLines: () => Promise.reject(new Error("notes are not used here")),
  knows: () => Promise.reject(new Error("notes are not used here")),
  knowsAll: () => Promise.reject(new Error("notes are not used here")),
  hidePattern: () => Promise.reject(new Error("notes are not used here")),
};
