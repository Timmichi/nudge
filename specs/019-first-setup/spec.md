# 019 First setup: spec

Status: screens 1 to 10 are in the app. On 2026-12-30 Tim chose a new look and opening, "Night into clean sky", from five
to try on the phone; it's built and waits for Tim to try it. Still to come: Leo's hopes on Leo's page, and hopes in the
overnight ideas.

A light comes on when you think of a friend. Nudge saw yours, followed it and found you. Then you use Nudge once, on the
friend whose light it was. It takes a few minutes and ends on Today. It shows what Nudge is for, and it must never feel like a list of
chores.

## The screens

| # | Screen | What happens |
|---|---|---|
| 1 | **The light** | Night. "Far away, Nudge saw a light come on." You tap the light and follow it down: "Someone was thinking of a friend." "So it followed the light." "And it led to you." |
| 2 | **Hello** | Nudge's home, early morning. "I'm Nudge. I followed the light to you. One comes on when you think of a friend." and "Hi, Nudge". |
| 3 | **What are you hoping for?** | Six answers, pick any. Then "I can help with that. I'll tell you when it's a good time to reach out, and help you think of what to say." and "Let's start with one friend". |
| 4 | **Whose light was it?** | One person, from Contacts or typed. "Someone you've been thinking about." From here their face is in the light. |
| 5 | **"So it was Leo's light."** | One small question at a time to get you thinking, as the title. You write the text yourself, in Messages. A quiet link, "Leo has something coming up", is there for when that's true. |
| 6 | **Did you text Leo?** | Back from Messages. "Yes, I did" plays the light moment. |
| 7 | **What would you like with Leo?** | Get closer, Not drift apart, Get back in touch, Go gently. Pick any. One line under them says how often, with Change. |
| 8 | **Sign in with Apple** | "Sign in so Nudge remembers Leo, even if you change phones." |
| 9 | **When Nudge is back** | "Go live your day. I'll be back Friday to hear how it went for Leo." After a text it starts with "Leo's light is on." "Tell me on Friday" asks for notifications; "I'll check the app myself" doesn't. |
| 10 | **Today** | "Want me to show you around? It takes under a minute." |

- **Skip** on screens 1 and 2 goes to screen 3, which then starts with "I'm Nudge. I help you stay close to your friends."
  Screen 7 can be skipped too, and "Not now" on screen 5 goes on without a text.
- **"I already have an account"** is on screens 1 and 3. It goes to Sign in with Apple, then to Today.
- **The look** (Tim, 2026-12-30: the painted art, blended with the app's own look): it starts at night and gets lighter
  screen by screen until it is morning. After the hello the painting lifts and melts into the same sky as Today. The
  questions use Today's white cards, buttons and type. The friend's light stays on screen from screen 4 to the end.
  Always the light look, whatever the phone is set to. With Reduce Motion the scene holds still.

### Screen 3: hopes
Get closer to my closest friends · Stop drifting apart from people · Get back in touch with someone · Know what to say ·
Feel less nervous about reaching out · Something else.

"Something else" has no box to type in. The page's box says "The Nudge team reads this", and nothing sends it to the team
yet.

### Screen 4: someone you miss
If you picked "Get back in touch with someone", it also asks "Is there someone you miss?" You can save them for later or
start with them now. Saved for later, they become a friend with no rhythm, so you're never late with them.

### Screens 5 and 6: your text
- **Nudge never writes the text** (Tim, 2026-12-29). Everyone texts in their own way, and it could be about anything.
  Most of the time nothing big is going on with a friend, so the questions fit an ordinary week: what made you think of
  Leo, the last thing you laughed about, something Leo would like. They're fixed, never AI. "Another question" shows the
  next one, and after the last the first comes back.
- **"Leo has something coming up"** opens one box for it in your own words, and when: today, one of the next 5 days, or
  "Later or not sure". The box grows down as you type, so you always see what you wrote. It goes in your notes and
  decides when Nudge is back. It never becomes a text.
- **Text Leo** opens Messages with nothing written. Nudge can't see if you sent it, so back in the app it asks "Did you
  text Leo?" "Yes, I did" plays the light moment. "Not yet" returns to the question.
- **Not now** asks when to remind you: This evening (from 8 AM to 6 PM), Tomorrow at 10, Pick a time, or No thanks.
- **From 10 PM to 8 AM** the main button is "Remind me tomorrow at 10" ("this morning at 10" after midnight), with "Text
  now" under it.
- **The light moment:** "There it is! That's the light I followed here." The bubble pops and its light goes to Leo: "Look!
  Leo got some of your light." Stars fly back: "And yours got brighter. Those are your stars." It plays only after "Yes, I
  did". It shows no number, as the server counts stars after sign-in.

### Screen 7: how often
- What fits your hopes is picked already. Get closer suggests every 2 weeks, anything else every month. Change offers every
  week, 2 weeks, month or 3 months.
- With only Get back in touch, there's no rhythm: "No schedule until you've talked".
- Skipping it saves every month and nothing else.

### Screen 9: the day Nudge is back
Always a real day within a week, and always something Nudge then does. The first that fits:

| You | It's back | As a reminder |
|---|---|---|
| Asked to be reminded to text Leo | At the time you picked | "Text Leo", with what's coming up in its details, or else the question you were on |
| Said Leo has something on a day | The day after | "Ask Leo how it went", with your words in its details |
| Said Leo has something, with no day | In 5 days | "Ask Leo how it's going", with your words in its details |
| Saved someone you miss | In 5 days | "Say hi to Priya" |
| None of these | In 5 days | "Add a second friend" |

It's saved as one ordinary reminder (`specs/012-reminders`), so it needs no new server code (Tim, 2026-12-29). "Tell me on
Friday" gives it a ping: at the time you picked for a text to Leo, at 10 AM for the rest. "I'll check the app myself" leaves
it in the tray with none. If the time has passed before it's saved, it's saved for today with no ping, as the server
refuses one in the past. On the page it's a bubble on Today. A bubble on a later day comes with occasions, and this can
move to it then.

### Screen 10: the tour
It's offered once, on Today, and played on practice things that save nothing: hold a bubble and drag it to Did it, swipe to
another day, open the reminders, then "Stuck? Ask me here." Stop is always there. Settings has "Show me around".

### After the tour: a tip on each other tab (Tim, 2026-12-30)
The first time you open Coming up, Friends or Notes after the setup, Nudge dims the screen, lights up one real thing and
says what it's for. Each tip shows once.

| Tab | Lit up | Nudge says |
|---|---|---|
| Coming up | The first plan or reminder you can open | "What's after today" / "Tap a plan to open it." ("Tap a reminder to open it.") |
| Friends | The first friend in the list | "Tap Leo to see more" / "Your plans, notes and how often you catch up." |
| Notes | New note | "Keep what you learn" / "A new job, a trip, a favorite cake." |

- "Got it" ends the tip. So does tapping the lit thing, which also does what it always does. The dimmed part does nothing.
- With nothing to light up yet (nothing coming up, no friends), the tip waits until there is.
- It never shows over something else that's open: the box, search, the reminders, the drawer, a sheet.
- The tips are kept on the phone and go when you sign out. "Show me around" in Settings brings all three back.

## What gets saved (Tim, 2026-12-29)

| Answer | Where |
|---|---|
| What are you hoping for? | New: `users.hopes`, a list of `closer`, `steady`, `back`, `words`, `gentle`, `else`. Empty when never asked. |
| What would you like with Leo? | New: `friends.hopes`, a list of `closer`, `steady`, `back`, `gentle`. Empty when never asked. |
| How often | `friends.rhythm_days`, as now. Empty means no rhythm. |
| What's coming up | A line in your notes, tagged to Leo, as now |
| When Nudge is back | A reminder, as now |

`PUT /v1/me` takes `hopes`, and adding or changing a friend takes theirs. No new table or endpoint.

**What the answers change:** screen 7 starts from your hopes, and Leo's answers suggest how often. After you tap Allow for
AI, the overnight ideas get both lists: Go gently means short, easy ideas, and Get closer means more time together. No
other rules hang on them. You can change Leo's on Leo's page, next to how often.

## Rules

- **Who sees it:** anyone signed out on a phone that hasn't finished it. "I already have an account", or being signed in
  already, counts as finished. Signing out later shows the plain sign-in screen.
- **Everything stays on the phone until sign-in.** Phone numbers never leave it. No AI is used in the setup.
- **Saved in order after sign-in:** the time zone and hopes, the friend, the note, what you did, someone you miss, then,
  after screen 9, the reminder. Without the friend nothing after it is saved. Past that, one failing doesn't stop the
  others: what you did is saved even when the note can't be.
- **If something fails** it says "Couldn't save Leo" with "Try again", which sends only what isn't saved yet and never adds
  anyone twice. A quiet button goes on to Today, so nobody gets stuck. What you did counts on the day you did it, however
  late it's saved.
- **A friend you already have** (same contact or same full name) is used as they are, and their rhythm isn't changed. One in
  Recently deleted is brought back.
- **Words about suicide or self-harm** in the box for what's coming up show the crisis screen as soon as you go on, and the
  setup doesn't carry on with them. The phone checks its own copy of the server's list, and the server checks them again
  when it saves the note. The crisis screen always shows above the setup.
- **You set the pace.** No screen moves on by a timer alone; a tap always does it.
- **A friend added today isn't due today,** so the setup never says Leo is waiting or late.
- **Notifications:** iOS asks only after "Tell me on Friday". If you chose to check yourself, what the setup saved
  doesn't make it ask; the next save that leads to a notification does (`specs/012-reminders`, decision 7).
  The morning check-in and the flame screens wait until the setup is closed.
- **Replay the setup** in Settings shows every screen with "Practice" at the top, saves nothing and asks for no sign-in.

## Nudge and the light

- It's "it" or "Nudge". Three eyes, violet, no arms, hands or accessories. It stands on the ground and can't fly.
- Closed eyes are plain low curves. Its smile is small. Only filmed clips move its body; a still picture is never bent.
  Moving the whole figure is fine.
- The light is yours, and stars are your light. There's no second thing to collect, and nobody says "love".
- **On Today it's the same light:** when you mark a friend's bubble done it pops, their face lights up where it was, and
  the stars fly from it to your count, in about a second. It still lights up when you've reached the week's limit on stars.
  Only the friends you did it with light up: with Sam and Priya, marking Sam's part done lights Sam. Skipping lights
  nothing. With Reduce Motion the face lights up and nothing flies.
- **Clips** are HEVC films with a see-through background, 560 by 752. The six used come to 1.8 MB, from 17.7 MB on the page.
  Still pictures are at most 200 KB each.
- **Reduce Motion** shows still pictures with the same words. **VoiceOver** reads alien letters as a plain label.

## Later

- Your avatar (`specs/017-photo-avatars`) and the subscription offer at the end of the tour, once each works in the app.
- "Something else" with a box, once what you type reaches the team.
- Carrying on where you left off if the app closes halfway. For now it starts again.
- Remembering across phones that you finished it, and counting where people stop.

## Checks

- Unit tests: the order of saves and trying again after each failure; a reminder whose time has passed; an existing and a recently deleted friend; the day
  Nudge is back, for each row of the table; the night button at 10 PM and 8 AM; crisis words in each box; practice sending
  nothing; who sees the setup.
- Two journeys on the simulator: the whole story, and one that skips it.
- Pictures: light and dark, a short, a long and a 60-letter name, the largest text, Reduce Motion.
- By eye, frame by frame, on a small and a large iPhone: the antennae, the hop out and the closed eyes.
- On a real iPhone, and the app's size before and after.
