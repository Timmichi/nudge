# 019 First setup: spec

Status: Tim said on 2026-12-27, after trying it as a web page: "I'm okay putting into the app and testing it on the
phone, actually testing it and real." Tim also asked for more on why Nudge exists: it's there to make keeping up with
friends fun, and it must never feel like a list of chores.

It takes about 3 minutes and ends on Today with one real friend in it.

## The steps

1. **Meet Nudge.** "Hi, I'm Nudge. I help you keep up with your friends." "I already have an account" goes to Sign in
   with Apple and skips the rest.
2. **Why it's here.** One screen that moves, with three short lines. "Good friends drift apart": four friends float
   away. "I bring you something small": Nudge brings a bubble back, and you pop it. "It's meant to be fun": the friends
   come back. "There's no feed and nobody to impress. A quick text counts."
3. **Pick a friend.** One person, from Contacts or typed.
4. **How close.** Inner circle, Close friends, Good friends or Keeping in touch. Under it: "Most people have about 5
   very close friends, and see them most often." (Robin Dunbar's research.) "Leo never sees your answer."
5. **What's new with Leo.** A tap ("New job", "Moved") or your own words. It becomes a note on Leo's page. Can be
   skipped.
6. **Your first bubble.** It says to ask about the new job, or to say hi, and it's marked optional. Tap it to text or
   call Leo for real, or to say what you did. "Not now" carries on. Nothing is locked.
7. **Sign in with Apple.** "Sign in to save Leo." Everything picked so far is held on the phone until here.
8. **Your flame.** The flame and stars as the server counted them. After "Not now" there's no flame to show, so it says
   when Nudge brings Leo up next: "Nudge brings Leo up by Sun Jan 10."
9. **A promise.** "Want to plan something with Leo?" opens the app's own new-promise sheet. Can be skipped.
10. **Tell Nudge.** One example of what you can type there, then "Go to Today".

A friend added today isn't due today, so the setup never says Leo is waiting or late.

## Rules

- **Who sees it:** anyone signed out on a phone that hasn't finished it. Signing in with "I already have an account"
  counts as finished, and so does being signed in already. Signing out later shows the plain sign-in screen.
- **What gets saved, in order, after sign-in:** the time zone, the friend, the note, then what you did. If you already
  have a friend from the same contact or with the same full name, that friend is used and their rhythm isn't changed. If
  one step fails, it says "Couldn't save Leo" with "Try again", which carries on from the step that failed. Trying again
  never adds Leo twice.
- **A friend in Recently deleted** is brought back, as when you add them from Friends.
- **Replay the setup** is a row in Settings. It shows every step with "Practice" at the top, saves nothing, asks for no
  sign-in and changes nothing you have. In practice the flame step shows the flame and stars you have now.
- **The crisis screen** (its own window) always shows above the setup. The morning check-in and the flame screens wait
  until the setup is closed.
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
