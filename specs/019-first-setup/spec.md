# 019 First setup: spec

Status: Tim said on 2026-12-27, after trying it as a web page: "I'm okay putting into the app and testing it on the
phone, actually testing it and real." Tim also asked for more on why Nudge exists: it's there to make keeping up with
friends fun, and it must never feel like a list of chores. Later that evening Tim asked for it to say who it's for, how
it differs from a reminder app and why not text friends without it, and added: "They should be able to feel the value of
it too." So the reasons stay short, and the first real text (step 6) carries it.

On 2026-12-28 Tim asked for it to be finished for testers, then put its opening on hold so the rest isn't held up by it.
So steps 1 and 2 aren't in the app yet: the setup starts at step 3, and "I already have an account" is there.

It takes a few minutes and ends on Today with one real friend in it.

## The steps

Steps 1 and 2 are on hold.

1. **Meet Nudge.** "Hi, I'm Nudge. I tell you when to say hi to a friend. A quick text counts." "I already have an
   account" goes to Sign in with Apple and skips the rest.
2. **Why it's here.** Two short screens:
   - "I remember what's new": a bubble says "Ask how week one went", with "Priya started a new job" under it. "Tell me
     Priya has a new job and I'll remind you to ask about it. Tap the bubble." You pop it.
   - "Can't I text them myself?" "Yes, please do. I'm for the weeks you forget, or don't know what to say."
3. **Pick a friend.** One person, from Contacts or typed.
4. **How close.** Inner circle, Close friends, Good friends or Keeping in touch. Under it: "Most people have about 5
   very close friends, and see them most often." (Robin Dunbar's research.) "Leo never sees your answer."
5. **What's new with Leo.** A tap ("New job", "Moved") or your own words. It becomes a note on Leo's page. Can be
   skipped.
6. **Your first bubble.** It comes straight back with what you said: "Ask about the new job", or "Say hi" if you
   skipped, and it's marked optional. Tap it to text or call Leo for real, or to say what you did. After a tapped
   answer the text is ready to send ("Hey Leo, how's the new job going? I want to hear about it."). After your own words
   it's a plain hello with what you typed shown above it. "Not now" carries on. Nothing is locked. Then: "You asked Leo
   about the new job. That's what I'm for. I'll bring Leo up again by Sun Jan 10."
7. **Sign in with Apple.** "Sign in to save Leo." Everything picked so far is held on the phone until here.
8. **Your flame.** The flame and stars as the server counted them. After "Not now" there's no flame to show, so it says
   when Leo comes up next: "I'll bring Leo up by Sun Jan 10."
9. **A promise.** "Want to plan something with Leo?" opens the app's own new-promise sheet. Can be skipped.
10. **Tell Nudge.** One example of what you can type there, then "Go to Today".

A friend added today isn't due today, so the setup never says Leo is waiting or late.

## Rules

- **Who sees it:** anyone signed out on a phone that hasn't finished it. Signing in with "I already have an account"
  counts as finished, and so does being signed in already. Signing out later shows the plain sign-in screen.
- **What gets saved, in order, after sign-in:** the time zone, the friend, the note, then what you did. If you already
  have a friend from the same contact or with the same full name, that friend is used and their rhythm isn't changed. If
  one step fails, it says "Couldn't save Leo" with "Try again", which carries on from the step that failed. If only the
  note fails, what you did is still saved. Trying again never adds Leo twice. A quiet button goes on to Today without
  saving, so nobody gets stuck there. What you did counts on the day you did it, however late it's saved.
- **Words about suicide or self-harm** in "What's new" show the crisis screen as soon as you tap Next, and the setup
  doesn't go on with them. The phone checks its own copy of the server's word list, as there's no account yet. The
  server checks again when the note is saved.
- **A friend in Recently deleted** is brought back, as when you add them from Friends.
- **Replay the setup** is a row in Settings. It shows every step with "Practice" at the top, saves nothing, asks for no
  sign-in and changes nothing you have. In practice the flame step shows the flame and stars you have now.
- **The crisis screen** (its own window) always shows above the setup. The morning check-in and the flame screens wait
  until the setup is closed.
- **iOS's notification question** comes up once, on Today, after the setup has closed and with nothing else open. It asks
  if the friend was saved with a catch-up rhythm, or a catch-up or a promise was saved (Tim, 2026-12-28; see
  `specs/012-reminders`, decision 7). It never asks in practice or after "I already have an account".
- Text and call open Messages and the Phone app. Nudge can't see whether you sent it, so it asks: "Did you text Leo?"
- Phone numbers stay on the phone. No AI is used in the setup.
- It uses parts the app already has, with no new table, column or endpoint.

## Not in it yet

These steps are on the web page. Each joins the setup when its feature works in the app: friend links
(`specs/018-friend-links`), your avatar (`specs/017-photo-avatars`), and the subscription offer with "Not now, ask me in
a week".

## Later

- Carrying on where you left off if the app closes halfway. For now it starts again.
- Remembering across phones that you finished it.
- Counting where people stop. It needs an analytics choice first.

## Checks

- Unit tests: the order of saves, trying again after each failure, an existing friend, a friend in Recently deleted,
  "Not now", practice sending nothing, and who sees the setup.
- One journey on the simulator: setup to Today with the test sign-in. The other journeys start with the setup finished.
- Pictures: light and dark, a short and a long name, largest text size.
