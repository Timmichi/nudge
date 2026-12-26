# 009 The app's frame (every tab): spec

Status: DECIDED by the founder on 2026-12-14 in the motion prototype (branch `motion-prototype` at `74e433d2`; the
rules are in `nudge-rebuild-spec.md`, "The app's frame on every tab"). This file adds the numbers building needs,
taken from that build, and what is left open. No server change: it is iOS only.

## What changes for you

1. **A menu instead of the gear.** ≡ at the top left of every tab (or a swipe in from the left edge) opens the
   drawer: you, your streak and stars, Invite a friend (later), Help and feedback, Settings.
2. **Today's bottom:** "Tell Nudge anything…" and the reminders button beside it, then the tabs.
3. **Friends, Coming up and Notes:** the soft page; the page's name beside the menu, on a bar that frosts
   over as you scroll; at the bottom right, Nudge's orb and search above the tabs; the tabs shrink to one circle while you
   scroll down.
4. **Typing** happens in a box docked on the keyboard, with "＋ Promise", "＋ Reminder" and "＋ Note" above it. On
   Today those chips sit above the action bar all the time (Tim, 2026-12-16; `specs/014-quick-promise`).
5. **Search** is a roomy field docked on the keyboard; the tabs stay put.

## Numbers (from the prototype; to tune on a phone)

- **Motion:** one spring for the chrome, response 0.34 s, damping 0.92; with Reduce Motion an ease of 0.2 s. A tab
  change plays the selection haptic; the pill and the bottom's glass move on that spring, and the pages swap in one
  frame, with no fade, as in iOS's own tabs (Tim, 2026-12-22: switching "feels kind of slow" with "a brief flash",
  where other apps are instant; the fade through of 2026-12-20 showed the bare backdrop between the two pages). Behind
  them is one backdrop, Today's sky or the soft page, swapping with the page. The lists' header bar swaps with Today's
  header in the same frame, so the menu stays put. Every tab's page stays loaded while another shows, so it keeps its
  scroll and state, and coming back shows what was there, never a loading state. A hidden page takes no taps, is
  hidden from VoiceOver and pauses its own motion (Today's bubbles, its header art). VoiceOver finds only what shows:
  one menu button and one page name, never the closed menu, words behind an open tray, or a decoration. Friends, Coming up and Notes
  share one header bar; Today keeps its own, with its chips. Going between any two tabs, Today included, the menu
  stays put and the page's name changes in the same frame as the page. The bar frosts over with the list showing.
- **Glass:** iOS 26 Liquid Glass, regular. Over the soft page: tinted grey (50%) at 12% plus a hairline rim of ink
  at 8%, 0.75 pt. The bottom pieces share one glass group (spacing 12) with a shadow (black 10% on the soft page, 5%
  on Today; radius 14, y 4), so they morph into each other: the pill, the orb and the typing box are one piece; the
  search button and the search field are one; the tab capsule and its condensed circle are one. Opening over Today, the
  box doesn't grow out of the pill: morphing, it hid the words for 0.4 seconds. It's whole from the first frame, its
  words in it, the tabs and buttons gone, and rides up on the keyboard (Tim, 2026-12-23, from the film); closing, it
  goes back into the pill.
- **Soft page:** light 0xF5F7FA with Today's sky at 8% fading to nothing over the top quarter; dark stays 0x0A0B0F.
  Cards: white, a 1 pt edge of ink at 6%, a soft shadow (black 3.5%, radius 8, y 2), radius 18 (20 for a group).
- **Bottom:** 16 pt from the sides. Tab capsule 64 tall, 5 inside; icon 18 (semibold when picked), label 11
  semibold; picked tab maroon on a pill of ink at 7%, the others ink. Row items 50 tall with 8 between.
  - Today: the pill (Nudge's mark, "Tell Nudge anything…" at 16 in ink soft, the mic in a 40 pt circle of maroon at
    12%), then the reminders button (66 × 50: a checklist and the number left), then the tabs.
  - The other tabs: the orb (50) and the search button (50) at the right, above the tabs. Scrolling down 30 pt past
    where the scroll last turned condenses; scrolling up 30 pt, or being within 24 pt of the top, expands; a new tab
    starts expanded. Condensed: the tab's circle on the left, the orb and search on the right, one row.
- **Typing:** docked 8 pt above the keyboard and 8 pt from its sides; the chips (36 tall, 15 semibold, 14 inside)
  above the box; the box radius 25, text 17, 16 pt above and below the words, two lines tall when empty (76 pt), growing
  as the words wrap up to half the room above the keyboard, then it scrolls (Tim, 2026-12-15); its round 36 pt button,
  8 pt into the box's bottom-right corner: the mic (maroon on maroon 12%) while empty, send (white on maroon) with
  words, stop while listening. The page under it gets a frosted
  veil (thin material at 55%); tapping the veil closes the box.
- **Search:** a 44 pt field with the magnifier, a clear button and Cancel, docked like the box. With words typed and
  the keyboard put away (a tap outside, a scroll), the field stays docked at the bottom, where the keyboard was;
  tapping it, or clearing it, brings the keyboard back.
- **Putting the keyboard away in a sheet:** a strip on the keyboard's top edge carries the hide-keyboard icon at its
  right; a tap outside a field or a drag down puts it away too, and the sheet keeps its height
  (`specs/013-edit-in-place`, Tim, 2026-12-16; it replaced the 2026-12-15 Done). Return in a field of several lines,
  like Details, only adds a line, so the icon is how to reach the sheet's buttons without a drag, with VoiceOver too.
  Not on the action bar's box, which has send.
- **A tap outside** the reminders tray or empty search, on the page, closes it on the chrome's spring, by the same
  morph as its own close, and goes no further; the bottom's buttons still work (rule in `nudge-rebuild-spec.md`). The
  pill under Today's day strip isn't outside: a tap on it, or on its Undo, reaches it and the tray stays open (Tim,
  2026-12-21). Under what the pill says, a reminder's or a promise's words take one line, ending in "…" when they're
  longer, so they never make the pill taller. The tray stops under the pill's place (`specs/012-reminders`, the four
  rows). Only with the largest text on a small phone does it cover that place, and there the pill is drawn in front of
  it.
- **Header:** sides 22, one row 46 tall: the menu (a 44 pt glass circle, ≡ at 19 semibold), 10 pt, the page's name
  (28 bold rounded, ink). There is no big title under it and no count. As a list scrolls 50 pt the bar frosts over
  (regular material, black over it in dark, reaching 14 pt below the bar and fading over its last 22 pt). A pushed
  page's Back sits on the same frost, and a list's rows fade out behind the bottom tabs (2026-12-22).
  - Today's name is the day showing: "Today", with its date on the strip's dark card ("Tue, Nov 24"), or another day's
    date ("Nov 25"), with today's small pill in the strip still saying "Today". The weekday is left out because the
    picked day's pill right under it says "Wed" (Tim, 2026-12-23), and it is the same with or without a streak.
    VoiceOver reads "Wednesday, November 25". Picking a day, by a tap or a swipe, brings its pill fully into view;
    nothing brings it back when someone then scrolls the strip away by hand. Beside a long streak and many stars the
    date shrinks a little, never cut or wrapped. As the strip moves, the old name fades out before the new one fades
    in, so they never overlap; today's wide card and small pill in the strip swap the same way.
  - The streak and stars, at the right on Today, are one glass pill, the menu's glass and its 44 pt height, and one
    button (Tim, 2026-12-23; `specs/008-stars-streak`, item 7). They had no glass before, so as not to read as more days
    above the strip.
  - On Coming up, Friends and Notes a pill ("Note deleted · Undo") shows in the place of the page's name (Tim,
    2026-12-26): the name fades out, then the pill fades in there, and the other way round when it leaves. The bar and
    the list never move. On Friends it stops before Add a friend. A message too tall for the bar grows down over the
    list, Undo goes under the words where it would leave no room for a whole word, and a gold pill comes in under the
    first. VoiceOver still has the page's name as its heading. Changing tabs shows the right name or pill at once.
    "Couldn't save your note" stays until it's dealt with, so it sits at the top of the list and the name stays; it makes
    way while another message shows. Today's pills stay under its strip.
- **Drawer:** 300 wide; the page slides 280 right with rounded corners (44), a shadow and a dim of black 22% at
  most. An edge swipe starts in the left 20 pt; it opens past 35% of the way or on a fling past 70%, and closes the
  same way back (30%, 60%). Your photo (72, glass), name (22 bold rounded), the streak and stars chips (34 tall),
  then the rows.

## Not in this feature

- What sending from the box does: F9 (the action bar's chat). Until then, send and the mic say "Telling Nudge is
  coming soon", as Reminders does today.
- The reminders tray's insides and "＋ Reminder": F11. Until then the reminders button shows no number, and the tray
  it opens says "No reminders today" and "Reminders are coming soon".
- Notes' page: F8. Its tab still doesn't open.

## Open (asked in the PR, defaults used until answered)

- A. **Add a friend** has been a button in Friends' header. Default: it stays there, at the right of the first row,
  as the one exception to "nothing to tap up top", since it's rarely used; search still ends with "Add … as a friend".
- B. **The drawer's name and photo:** Nudge doesn't know your name today (Sign in with Apple may not share it).
  Default: your initials from Apple if shared, else a plain person symbol, and "You".
- C. **Dark mode:** the prototype is light only. Default: the same layout, with Obsidian's glass and page.

## Later

- On Coming up, Friends and Notes the box still grows out of the round button, and its words are blurred for about 0.2
  seconds as it opens (seen in the film, 2026-12-23). Over Today it's whole from the first frame; the same could go here.
- With the reminders tray open, a tap on the action bar takes the tray away in one frame as the box opens (2026-12-23).
  A fade of 0.1 to 0.16 seconds was tried and didn't show: the app draws nothing for about 0.2 seconds after the tap, and
  the fade is over by then.
