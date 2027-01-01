# 022 Ways to catch up: spec

Status: Tim OK'd the drawing on 2026-12-31 ("yes build the consistent version with pray for them"). Not built yet. The
look is the board "Exploring · ways to catch up, the same everywhere" in `nudge-explore-social.pen`.

**In one line:** Text, Call, Meet up and the rest look the same and come in the same order everywhere, Pray for them
joins them, and you can turn off the ones you don't use.

**Why:** they show in ten places today, in four shapes and four orders, and most of them say "stars" without showing one.

## What it does

1. **One order everywhere:** Text, Call, Meet up, Play, Give, Help, Think of them, Pray for them.
2. **Tiles wherever you pick one,** each with its icon, its name and the drawn star with its number. All of them show at
   once, three to a row and the last two side by side.
   - **Logging something you did** ("Texted", "Called", "Met up"): a due friend's sheet, "I did it earlier", "We caught up"
     on Friends, "Did you catch up?" after a reminder, and the morning check-in, where they replace the pills you swipe.
   - **Planning it** ("Text", "Call", "Meet up"): Counts as on a promise, on a nudge's details and on the chat's card.
     Tapping Counts as opens the tiles inside the card, and picking one closes them. They replace the menus.
3. **The streak and stars page** keeps its list ("Stars for each"), in the same order.
4. **The dice's "Make it a…"** keeps its menu, in the same order, with no stars: you're choosing an idea there.
5. **Pray for them** ("Prayed for them") earns 10, like Think of them. It's off until you turn it on.
   - On, a promise whose words say pray ("Pray for Noah") counts as Pray for them.
   - Off, it counts as Think of them, as before.
6. **Settings › Ways to catch up** lists all eight with their stars and a switch each. Text, Call and Meet up say "Always
   on", so there's always a way to log a catch-up. Words: "Turn off the ones you don't use and they leave your lists. What
   you already logged stays."
7. **Turning one off** takes it out of the tiles, Counts as, the dice's menu and the stars list. Old catch-ups and promises
   keep theirs, and a promise that counts as one you turned off still shows it on its own Counts as.
8. The choice is saved with your account, so a new phone has it too.

## The API

- `countsAs` has an eighth value, `pray_for_them`, 10 stars.
- `GET /v1/me` has `hiddenKinds`, the ones turned off. Everyone starts with `["pray_for_them"]`.
- `PATCH /v1/me` takes `hiddenKinds` (the whole list) and `notifications`, either one or both. Only `play`, `give`, `help`,
  `think_of_them` and `pray_for_them` can be in it; anything else is a 400.
- Hiding only changes what the app offers. The server takes any kind, so a phone that hasn't heard about a change yet
  never has a save refused.
- Nudge's AI never answers with `pray_for_them`, since most people have it off. "Make it a… Pray for them" asks it in
  words, and the server saves the kind. Asked what you did for Think of them, the chat counts Pray for them too.

## Left out

- Changing how many stars each earns: if you can set your own amounts, stars stop meaning anything.

## Later

- Adding your own ways. Nudge would have to learn what each new one means.
- The chat counting "Pray for Noah" as Pray for them when it's on. Until then its card says Think of them, and you can
  change it there.
- Nudge can still suggest one you turned off, such as a game while Play is off.
- An older copy of the app can't read Pray for them, so Today doesn't load there. It takes a second phone that hasn't
  updated. Before there are many users, the server should send that phone Think of them instead.
