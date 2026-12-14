# 007 Hold and drop, and Show up now (F6): plan

Status: DRAFT (2026-12-14), waiting on `spec.md`'s Open (A to E). For today's users only (CLAUDE.md, "Build for
now"). Builds on F5 (merged through `0012_rerolled`).

## API (`apps/api`), one small stack

- **Migration `0013`**: `ai_calls.purpose` gains `text_draft`, `ai_calls.bubble_id` (uuid, nullable, ON DELETE SET
  NULL), added NOT VALID then validated, as `0011` does. If C is "now", `notes` and `note_lines` with their CHECKs
  (text 1 to 500, one note per user per day).
- **`src/modules/ai/`**: a `text_draft` call (short name, the bubble's words and kind; F8's notes later), structured
  output checked with Zod, the same caps and log as reroll; no words kept.
- **`POST /v1/bubbles/:id/draft`**: Text bubbles only; drafts per bubble from `ai_calls` (B); `actionId` resends
  answer the same draft. Into `openapi.json`, then the Swift client.
- **`POST /v1/note-lines`** (if C is "now"): adds a `remember` line, tagged to the friend, to today's note.

## iOS (`apps/ios`), a second stack

- **Show up now** on the hold stage (a promise's lower-right pill) and as a button on both details sheets; "Show up
  now instead" on the promise-from-drop sheet; Remind me instead with F4's "Soon" tag.
- **`ShowUpSheet`**, one view with a part per kind, from the seven final frames; Text uses the draft call and A's
  answer (`MFMessageComposeViewController` or an `sms:` link); Call a `tel:` link from the contact's numbers (read on
  the phone with the existing contact access, never sent to the server); Directions an Apple Maps link.
- **Welcome back**: the waiting Show up now kept on the phone (bubble id, kind, Nudge day), shown on the next return
  the same Nudge day; its answers go through F4's done.
- **Anything to remember** (if C is "now") after We talked or a done on Text, Call, Meet up.
- New look pieces (the draft's blue message bubble, the welcome-back sheet) go into NudgeUI in their own PR, with
  previews and screenshots, for Tim's OK (CLAUDE.md, UI components).
