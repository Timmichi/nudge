# 009 The app's frame: plan

Status: DRAFT (2026-12-14). iOS only, no API change. The reference is the motion prototype at `74e433d2`
(`prototypes/upnext-motion/Sources/BottomChrome.swift`, `Chrome.swift`, `Tabs.swift`); its code is ported, not
redesigned. For today's users only (CLAUDE.md, "Build for now").

## NudgeUI (each component its own PR, with previews of every state and screenshots; Tim approves before use)

- **Tokens:** the chrome spring (`NudgeMotion.chrome`), the chrome glass over the soft page, the soft page
  (`nudgeSoftPage()`, replacing `nudgePlainPage()`), the card look.
- **`TabBar`:** the capsule with the sliding pill (`matchedGeometryEffect`) and the condensed circle.
- **`PageHeader`** and the new **`TodayHeader`:** the menu button, the first row, the collapse driven by a 0-to-1
  progress the screen passes in.
- **`ActionBar`:** the pill, the orb, the docked box with the chips and the growing field; **`RemindersButton`**.
- **`SearchBar`:** the search button and the docked field (replaces the in-list `SearchField`).
- **`Drawer`:** its contents; the slide and the edge swipe live in the app's root.

## App (`apps/ios/Sources`), stacked on the components

- **`HomeView`** becomes the root that owns the chrome, as the prototype's `RootView` does: the drawer, the bottom
  group over every tab, Settings opened from the drawer. Screens stop drawing their own action bar and tabs. Every
  tab's page stays mounted while another shows, faded out on the chrome spring, as in the prototype's `RootView`.
- **Today:** the new header; the pill and the reminders button; the board keeps clear of the bottom row (its height is
  a NudgeUI constant), and holding a bubble still hides the pill row and the reminders button (F6).
- **Friends and Coming up:** the soft page, the collapsing header (scroll offset → progress), search from the
  bottom (its text filters the list as the in-list field did), the bottom condensing on scroll. Filters stay in the
  list.

## Order

Wait for stack #263–#279 (Today's bottom line and day swiping) to merge, then rebase the screens on it.

## Checks

- Unit tests for the two rules with logic: the condense rule (30 pt past the turn, 24 pt from the top) and the
  header's collapse progress. Expected values come from this spec's numbers.
- App-only screenshots of each tab, at rest and scrolled, typing and searching, light and dark.
