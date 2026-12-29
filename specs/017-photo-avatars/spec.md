# 017 Your avatar from photos: spec

Status: APPROVED by Tim on 2026-12-27, tables included; not built yet. This replaces Q7: avatars come only from photos,
and the ready-made looks are gone. It settles Q14 and Q41. The subscription, prices, spending stars, friend emotes and
gifts each come with their own spec.

## What you can do when it's done

1. **Allow it.** The first time, a sheet says your photos go to Anthropic to be checked and to fal.ai to draw your
   avatar, that they must be photos of you, and that you must be an adult. No photo leaves the phone before you allow it.
2. **Add three photos.** The first is the face every version uses. The other two add outfits and hair.
3. **Pick your build and height.** Build: Slim, Standard or Round. Height: under 5'2", 5'2" to 5'5", 5'6" to 5'9", 5'10"
   to 6'1", or 6'2" and over. 5'6" to 5'9" is the normal size and each step is 5% bigger or smaller. A new height never
   needs a new drawing. Eye color and skin tone come from the photos, with six buttons for each to pick another.
4. **See three versions of yourself** and keep one, two or all three. Pick the one friends see.
5. **Make it move.** Pick a kept outfit and a move: Hanging out, Wave, Jump for joy, Dance or Send love. The avatar
   stands still until its clip is ready, and a notification says when it moves.
6. **Change something later.** Buttons for a jacket, hair, glasses and shoes, or type it. Or start again with new photos;
   the avatars you kept stay until you delete them.

The first testers get all of this with no payment and no stars. From the public launch, standing still is free and moving
needs the subscription (Q18).

Drawings take a minute or two and clips a few minutes. You can leave the page or close the app meanwhile.

**No photos, no avatar** (Tim, 2026-12-27). There are no ready-made looks to pick from. Until you make one, your own menu
shows the Nudge alien. A friend who opens your link sees the alien with your first name, and after linking they see you
as they do today: your contact photo if they have one, otherwise the ghost with your initials.

## On a friend's page

Needs friend links, which have their own spec.

- **It shows as soon as someone opens the link** (Tim, 2026-12-27: "leo should wave as soon as the link opens"). They see
  Leo's first name and avatar before signing in and before either of them confirms, and it waves if it has Wave.
- The link works once. Before sending it, Leo sees "Whoever opens this sees your name and avatar."
- Message apps open links to make a preview. A preview never uses the link up and never shows the avatar.
- **What a friend's phone gets:** the one avatar its owner picked, its height and its finished clips. It plays Wave once,
  then Hanging out on a loop, or shows the still picture when there are none. It never gets the photos or other outfits.
- **Hanging out is the default whatever the tag says** (Tim, 2026-12-27). A friend who is Far away doesn't look sad; the
  tag says it.
- **When you do what a friend asked:** Leo asks "Coffee on Saturday?", you tap "I'm in" and later mark it done. Your
  avatar then shows up on Leo's phone: moving if it has a clip, otherwise standing still with hearts or confetti the app
  draws. The drawing itself is never bent to fake a movement (Tim, 2026-12-28).
- **Any other promise is private in the first launch,** and doing it shows nothing on your friend's phone (Tim,
  2026-12-28). From v1.1, keeping a promise you two share shows your avatar in the same way.
- **Report** is on every friend's avatar and reaches Tim. Its sheet offers Block too. Block belongs to the friend link:
  it ends the link and hides both avatars from each other.

## What gets checked

| When | What | What you see |
|---|---|---|
| Adding a photo, on the phone | One clear face | "We can't see your face in this one. Try a photo facing the camera." |
| Adding a photo, on the server | Nudity, violence, a child | "We can't use this photo. Try one where you're dressed." The other photos stay. |
| Typing a change | Hair, clothes, glasses, facial hair, freckles, jewelry or makeup only | "We can't draw that. Try clothes, hair or glasses." Your words stay. |
| Typing eye color, skin tone, height or build | Only the buttons change these | "Use the buttons for eye color, skin tone, height and build." The rest of what you typed is drawn. |
| After drawing | One whole figure, standing straight, the right height, the same face as the first version, dressed, no logos | Nothing: Nudge draws it once more. If that fails too: "This one didn't work. Try again." |

- Swimwear photos are fine; the avatar gets everyday clothes.
- No logos, brand names, team badges or characters from films, games or cartoons, even when a photo or the typed words
  have one. That spot is drawn plain in the same color.
- Every blocked message has "Think we got this wrong?", which reaches Tim.
- After five blocked tries in a day, avatar changes pause until the next day.
- The photo and drawing checks use Haiku. This is a seventh AI job (main spec, section 5).
- A photo that looks like child sexual abuse is blocked with no explanation. The law on reporting it is under "Before the
  public launch".

## Photos and privacy

- Nudge's server deletes the photos once the three versions are drawn, and within 24 hours if something fails.
- Every request to fal.ai tells it not to store anything. Nudge keeps its own copy of the drawings and clips.
- Deleting an avatar or your account deletes its drawings and clips.
- Photos, typed changes and picture links never go in logs or Sentry.
- No real person's photo, drawing or clip goes in this repo, which is public. Tests use made-up people.

## How it runs

- The phone talks only to Nudge's server. The server queues the work with pg-boss, calls fal.ai (Nano Banana 3 for
  drawings, Seedance 2.0 Mini for clips) and saves the files in Supabase storage. fal.ai is a new outside service.
- Every drawing starts from a blank grey figure in the build you picked, with the same instructions and style pictures,
  so heads and bodies match between friends. A head more than 7% off is drawn once more.
- Clips are see-through HEVC video under 1 MB each.
- **Spending:** every request is logged with its cost. One monthly dollar cap, set on the server, covers everyone. At
  the cap: "New avatars are paused until Jan 1", with the real date.

## Tables

- `avatars`: owner, the run it came from (three versions share one), outfit number, waiting, ready or failed, its file,
  build, height, eye color, skin tone, kept or not, and the avatar it was changed from if any.
- `avatar_clips`: owner, avatar, move, waiting, ready or failed, its file. One per avatar and move.
- `users` gains the avatar friends see and when you allowed the photo sheet.
- Costs and blocked tries go in `ai_calls`, as new purposes, with no words or pictures kept.

## Endpoints

| Route | What it does |
|---|---|
| `POST /v1/avatars` | Three photos, a build, a height, and an eye color and skin tone if picked. Starts three versions. |
| `GET /v1/avatars` | Everything you have and what is still being made. |
| `POST /v1/avatars/keep` | The ones to keep. |
| `POST /v1/avatars/:id/changes` | Draws a changed copy. |
| `POST /v1/avatars/:id/clips` | Makes a move. |
| `PUT /v1/me/avatar` | Picks the one friends see, or changes its height. |
| `DELETE /v1/avatars/:id` | Deletes it with its files. |

A friend's avatar comes with the friend link's own endpoint, from the moment the link is opened. Someone else's avatar id
returns 404. A resend after a dropped connection never draws or charges twice.

## Order of work

1. Prove two things: a clip plays smoothly and see-through on a real iPhone, and the server, which runs Linux, can make
   that kind of file. The four test clips were made with Apple's tools on a Mac. This step also settles where the
   clean-up code runs, since the lab's is Python.
2. Try 10 to 12 people with different skin tones, hair, beards, glasses, ages and builds, Round included. This costs
   money and needs Tim's own yes first.
3. Photos, three versions and keep, standing still.
4. Moves, then changes and starting again.
5. Avatars on friends' pages, once friend links work.

## Before the public launch

- An hour with a lawyer: trademarks, the Take It Down Act's 48 hours to remove a reported picture, and reporting child
  sexual abuse material to NCMEC.
- Find out how long Google and ByteDance, who make the two models, keep what fal.ai passes them.
- The privacy policy names fal.ai and Anthropic, and Nudge shows a contact address.
- The terms say people may only add photos they have the right to use.

## Later

- A sad version of your avatar, for anyone who wants to make one (Tim, 2026-12-27).
- The subscription and paying for changes, moves and starting again (Q18).
- Friend emotes, after a test clip shows both faces hold up.
- Giving a friend a subscription, after an answer from Apple.
