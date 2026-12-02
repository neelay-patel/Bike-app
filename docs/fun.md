# The fun bucket: avatar, rider card, badges, holo cards, binder

Built 14 Nov 2026. Everything comes from the rider's own rides, by rules (`rideengine/analysis/collection.py`).
Our own drawing style, not a copy of any existing card game's art.

## Avatar (`rideengine/card/avatar.py`)
- Drawn in code as SVG from parts: skin (6), face (3), hair (5) and colour (6), beard (none, stubble, goatee, short,
  full) and moustache (none, moustache, handlebar) as two choices so any pair works, glasses (4), helmet / cap / none
  and its colour, jersey and stripe colours (10 each), pattern (band, sash, hoops, plain). The bike builder was dropped on 30 Nov 2026.
  Specs saved before beard and moustache were split keep their look (`clean()`).
- **Until a rider makes one**: the rider card shows a plain silhouette (never a default face), ride cards have no
  background figure, and the Binder shows "Make your avatar". The first Binder visit opens **four quick questions**
  (skin, hair, beard or moustache, helmet or cap) and the name; "More options" opens the full builder.
- One drawing everywhere: the builder's live preview (`POST /v1/avatar/preview`, swapped in place, no reload), the rider
  card, and **big and quiet behind every ride card's map** (tints of the map's blue, half opacity, under dots and route).
- Saved on the user (`PUT /v1/me {"name", "avatar"}`; `{"avatar": null}` removes it); unknown parts fall back to defaults.

## Rider card (`rideengine/card/rider_card.py`, `GET /v1/rider/card`)
- Ratings out of 99 from the **last 12 months**: Distance (top 3 rides, log scale 20 to 200 km), Climbing
  (top 3, 150 to 2,500 m), Speed (best average on a 30 km+ outdoor ride, 18 to 35 km/h), Endurance (longest
  time riding, 1 to 6 h), Consistency (weeks with a ride out of the last 26). Overall is the average.
- Rider type is the strongest rating: Rouleur, Climber, Flier, Diesel, Metronome. Neelay: Diesel, 80.

## Avatar, refined (30 Nov 2026)
Same flat, bold look, more people in it (mock: the canvas's "Seventh pass"). Ten hair styles (short, buzz, curly,
afro, bob, long, ponytail, bun, braids, none): long hair falls over the shoulders, and every style shows where it
would under a helmet or cap; braids are drawn as dots. Build: slim, medium or broad shoulders and neck. Earrings
for anyone (studs or hoops, gold with a thin dark edge so they show on every skin). No male/female switch; lashes were tried and dropped. Brows
sit higher with glasses and over shades, so nothing pokes out behind the frames. The builder draws each choice as
your own avatar, pictures only (POST /v1/avatar/choices: one SVG sheet per part, `choices_svg`). Quick steps: skin,
hair, build, details, helmet or cap, name. Saving the avatar redraws every ride card on screen (`avatarStamp`); the
server always draws cards with the current avatar.

## Badges (24)
Distance (50 to 200 km rides), Climbing (1,000 and 2,000 m days, an Everest month), Tally (1,000 to 10,000 km,
50 to 250 rides), Consistency (4, 10, 26-week streaks; every month of a year), Speed (fast fifty, thirty club),
Routes (10 and 50 home-loop laps, 10 times up a climb), Dawn patrol (started before 6:30 local time; rides far
from home use the local time there). Each records the ride and date it was earned; the rest show progress.
Earning one is a moment (30 Nov 2026): the ride's card carries a sand stamp in the map's corner ("BADGE · CENTURY", also on a shared card), the ride page shows it under the card, and the new-ride moment on Efforts gets a line for it.

## Moments between the badges: climb PRs and levels (30 Nov 2026)
Three sizes of win, **one celebration per ride**: badge, then PR, then level (the rest are listed quietly).
`rideengine/analysis/moments.py`, sent with GET /v1/collection (`levels`, `prs`) and each ride's profile (`prs`).
- **Levels**: every 500 km, 5,000 m, 25 hours and 25 rides, indoor riding counted. A round number that is a
  badge (1,000 km, 100 rides) is the badge's moment only. You's totals show "LV n", ten dots and how far to
  the next; the ride page says "Took you past 4,000 km: level 8."
- **Climb PRs**: faster than every earlier time up a climb you repeat, with at least 3 of them, by 2% or 5 s,
  whichever is bigger; road rides only. Faster but short of that is "close", said quietly, never celebrated.
  The ride page has a PR panel (tap to see it on the map). A PR doesn't take the card's headline.
- **Dot bursts** (`Moments.swift`, `DotBurst`): round dots in the card's five stripe colours that shoot out,
  hang, fall and fade only at the end; a badge's fan up across the screen (3.6 s), a level's burst from the
  total as it counts past the line (2.9 s), a PR's pop from its chip (2.3 s). None with Reduce Motion. Debug
  builds launched with `-burstDemo` show all three. Mock: the canvas's "Sixth pass".

## Holo cards
A ride is holo when it set an **all-time best** (distance, climbing, time, speed, power) or a **first** (first
100 km...), as of the ride's date. Climb times, home-loop laps and streaks don't count (too frequent). About 7 a
season for Neelay. Holo ride cards get an iridescent header that slowly shimmers (still with reduced motion).

## Season binder (`GET /v1/collection`, Binder tab)
One page per year: every ride's card in order (number in the year, route outline, name, distance), holo
cards marked, and an **empty slot for every week with no ride**. Tap a card for the ride. The rider card sits at
the front, then badges, then the binder.

## Privacy
Route outlines in the binder are only shown to the rider. Shared ride cards still cut the route around home.
