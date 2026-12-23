# 2026-12-22: The chat finds a friend's notes by meaning

Date: 2026-12-22
Decision: Note lines tagged to a friend get a vector from Voyage AI (MongoDB, hosted, `voyage-4-lite`, 512 numbers), stored in Postgres with pgvector (`note_line_vectors`). The chat picks a friend's lines by date first, then up to 10 closest in meaning merged with lines sharing a word, then the newest, still 40 in all. If Voyage is slow or down, the word match alone. The consent sheet and privacy text name MongoDB (version 3), and "Help Improve Voyage AI Models" is turned off in Atlas. Rule: `specs/015-notes`, "Notes found by meaning" and "For Tim's OK".
Founder's words: "No, we should search by meaning. It's to be a semantic search type thing, for sure. This is how chats work. We can't do exact word search stuff. This is not sustainable." Then: "Yeah, let's start with hosted. Is there a way we don't have to use Voyage AI, or is this the only option that we do have? If it is the best option, then I think it's fine." Then: "Sounds good. Let's spec it that way."
Was: lines sharing a word with the message (Postgres's English words), so "Did Mom have an operation?" missed "Mom has surgery next week".
Still for Tim's OK: the table and the `embed` purpose (the spec's "For Tim's OK").
Changed 2026-12-22 (`2026-12-22-chat-look-ups.md`): later. The chat's notes look-up, with search words Claude picks, comes first; Voyage, `note_line_vectors`, `embed` and consent version 3 wait until the look-up evals show search words missing real notes.
Changed 2026-12-23 (`2026-12-23-searching-notes.md`): built for Notes search only, without pgvector. The chat still waits.
