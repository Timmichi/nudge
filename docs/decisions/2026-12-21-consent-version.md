# 2026-12-21: Nudge asks again when the consent words change

Date: 2026-12-21
Decision: Allow sends which consent sheet words the app showed (1 before talk first, 2 since) and the server keeps it. An Allow on older words counts as none, so the chat answers `no_consent` and shows the sheet with the new words. Rule: `specs/010-nudge-agent`, "Fixed words", Consent sheet.
Founder's words: "yes"

Settings › Privacy (same day): a Privacy group on Settings with one switch, "Let Nudge use AI". Off happens at once, with no confirm, and the server forgets the Allow; on again goes through the same "Let Nudge use AI?" sheet as the chat; after off, the chat's consent card shows on your next message. Board: "Exploring · Settings › Privacy · take back AI consent" (nudge-explore-social.pen). Rule: `specs/010-nudge-agent`, "Fixed words", Consent sheet.
Founder's words: "yes lgtm"
