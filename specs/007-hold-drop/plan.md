# 007 Hold and drop, and Show up now (F6): plan

Status: DECIDED (2026-12-14). For today's users only (CLAUDE.md, "Build for
now"). Builds on F5 (merged through `0012_rerolled`).

## API (`apps/api`), one small stack

- **Migration `0015`** (F7 took 0013 and 0014): `ai_calls.purpose` gains `text_draft`, `ai_calls.bubble_id` (uuid, nullable, ON DELETE SET
  NULL), `ai_calls.action_id`, `bubbles.draft_text` and `draft_friend_id`, added NOT VALID then validated, as `0011` does. `note` and `note_tag` as section 5 of
  `nudge-rebuild-spec.md` has them (one note per user per day; lines with stable ids).
- **`src/modules/ai/`**: a `text_draft` call (the picked friend's short name, the bubble's what, details and kind, and `tell` when sent; F8's notes later), structured
  output checked with Zod, the same caps and log as reroll; no words kept.
- **`POST /v1/bubbles/:id/draft`**: Text bubbles only; drafts per bubble from `ai_calls` (B); the draft and its friend are saved on the
  bubble, so a resent `actionId` with an `ok` call answers it with no AI call (`spec.md`, The API). Into `openapi.json`, then the Swift client.
- **Change it (E, API approved 2026-12-15)**: the next migration (`bubbles.draft_action_id`, `draft_before`,
  `ai_calls.given_back`), saved in one update with `draft_text`; `change` and `current` on the draft call in place
  of `tell`, phone numbers and emails masked and put back as F9's tidying does; the count skips given-back calls;
  `POST /v1/bubbles/:id/draft/undo`, which change it is judged from the bubble row (`draft_action_id`), never from the latest `ai_calls` row. Then `openapi.json` and the
  Swift client.
- **`POST /v1/notes/today/lines`**: appends a line (id = `actionId`) to today's note and tags it to every friend sent.

## iOS (`apps/ios`), a second stack

- **Show up now** on the hold stage (a promise's lower-right pill) and as a button on both details sheets; Remind me
  instead with F4's "Soon" tag on the nudge's sheet. The promise-from-drop sheet is retired: one-tap Promise
  replaces it (`specs/011-one-tap-promise`); don't build "Show up now instead" on it.
- **`ShowUpSheet`**, one view with a part per kind, from the seven final frames; Text uses the draft call and opens Messages
  with an `sms:` link (A); Call a `tel:` link from the contact's numbers (read on
  the phone with the existing contact access, never sent to the server); Directions an Apple Maps link.
- **Change it** on the Text sheet: the three chips, the field with tap-to-talk (the action bar's mic once F9 builds
  it; typing until then), "Making it warmer…", "Made it warmer · Undo", "3 changes left" and the no-changes line.
- **Welcome back**: the waiting Show up now kept on the phone (bubble id, kind, the friends it's for, Nudge day), shown on the next return
  the same Nudge day; only "We talked" calls F4's done, with those friend ids; "Didn't reach him" and "Not yet" save nothing.
- **Anything to remember** after We talked or a done on Text, Call, Meet up.
- New look pieces (the draft's blue message bubble, the welcome-back sheet) go into NudgeUI in their own PR, with
  previews and screenshots, for Tim's OK (CLAUDE.md, UI components).
