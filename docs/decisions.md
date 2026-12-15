# Decisions, and why

Product decisions Neelay made, with the reasons, newest first within each topic. The rules that follow from them are
in CLAUDE.md; this is the background, for when a rule is questioned or a change touches one.

## Data
- **Strava is not a data source** (13 Nov 2026). Its API terms bar AI use and showing a user's data to others. Strava
  records nothing itself, so every ride is available from the device's own source anyway.
- **All data arrives automatically; no archive importers** (15 Nov 2026, `docs/coaching.md`). The rider signs in once
  per source and every ride arrives on its own.
- **Apple Health: read only what's needed.** Agreed 14 Nov 2026 (workouts, routes, heart rate, calories, distance;
  heart rate in the 3 minutes after each ride; VO2 max, HRV, resting heart rate, Cardio Recovery), widened 17 Nov 2026
  to power, cadence and speed from a Watch-paired sensor (the KICKR). Recovery data is never shown to other people.
- **Calories: the wearable wins** (Neelay's call), then energy from measured power, then the head unit.
- **Device totals beat GPS-derived ones** (barometric climbing, moving time, wearable calories). Scugog loop: the
  Garmin's 850 m barometric total wins over the 633 m from the GPX track.

## Zone 2 (24 Nov 2026)
- **Call it zone 2** (Neelay), the one zone name riders know; plain words for everything else.
- **One key number after a ride:** % of moving time in zone 2, then above and below, not every zone mapped.
- **The range:** 60-70% of heart rate reserve until the rider sets their own; checked from steady rides' drift, never
  changed by the engine on its own. Details: `docs/train-method.md` "Zone 2".

## Indoor riding
- **Indoor km and climbing count** (19 Nov 2026, replacing the 17-18 Nov "count 0" rule). Neelay: "As a rider I want
  credit", and hill training on Zwift is real work against gravity. They count in every tally, streak, Everest and
  month total, split out as `indoor`; All Time shows outdoors/indoors side by side.
- **Bests and single-ride badges stay road rides**, and there are no separate indoor bests or virtual segments: Neelay
  found them too cluttered. A Zwift hour shouldn't take "longest ride" from a real 105 km.
- **Only climbing a ride game reports counts** (Zwift, Rouvy); never invented from ERG power or Watch-only trainer
  sessions. Indoor rides never match real routes or climbs.
- **The indoor ride card has no power trace** (19 Nov 2026): Neelay found it told him nothing. It shows time, power
  and heart rate, plus Climbed when a ride game reports it.
- **Indoor mini cards**: a picture like the outdoor ones (Zwift's virtual route, else the session's power or heart-rate
  shape). First on wine (19 Nov), changed to pale blue with cobalt lines (20 Nov): wine felt aggressive or negative,
  and a whole new colour would have been out of place.

## Training (the Train tab, `docs/train-tab.md`)
- **Indoors or out is always the rider's choice** (21 Nov 2026). The plan's season only suggests the trainer in
  winter; sessions are named neutrally (Group ride, not Zwift group ride), Today says "indoors or out" with advice on
  where each suits, the tab icon is rising bars (not a trainer), Zwift export is offered for any structured session,
  and outdoor rides without power count by heart rate (long steady stretches at a sweet-spot or threshold heart rate).
- **Talking to Kova means a real riding coach, not plan edits** (24 Nov 2026). Neelay turned down "change the plan by
  talking" as the feature: small adjustments are low value, and every rider has a general LLM already. Kova's edge is
  having all the context in one place. So: ask anything, answered from the rider's own rides, plan, goal and recovery,
  with improvement guidance that matters (ride faster, ride further); changing the plan is one thing the coach can do,
  always previewed and confirmed. Mock-up: https://claude.ai/artifact/NfUMesPF1vjx24mvQXEenB.
- **Claude Sonnet 5.5 for the AI coach, with a usage meter (24 Nov 2026).** Neelay, conscious of cost, moved every AI
  call from Opus 5.5 to Sonnet 5.5 (half the price; the advice held up on his data, 1-3 cents a question). Riders
  get daily and weekly coaching allowances shown as a share used with when they reset, like Claude's own usage
  meter, never in money; only questions count.
- **The AI coach plans the week; the engine referees** (7 Dec 2026). Neelay felt the rules gave no sense of
  building: the same sessions every week, flat in base, watts that only rose on an "easy" tap, long rides that never
  grew. "Shouldn't the AI coach be able to optimise my training instead of us working this out?" So, for riders with
  the coach on, Claude chooses this week's open sessions (workout, size, minutes, a one-line why) and the watts,
  from six weeks of rides, how they felt and how each set went against its targets. `rideengine/analysis/coachplan.py`
  checks every plan against hard limits (job work at most 20% past the most ridden lately, watts at most 5% a week and
  15% above the estimate, the week's hours at most 10% over, no extra hard sessions or hard days back to back, an
  easier week stays easy, no step up when recovery is strained or the last ride wrecked or hurt, group rides stay
  group rides). A plan that breaks a limit goes back once with what it broke; then the rules' week stands. The rules
  stay the fallback whenever the coach is off. Rønnestad's 30/15s joined the library the same day (punch: ridden at
  121-150% of the hour's power the engine reads them as punch). About 2 cents a plan, a few a week.
- **One week, the one you see** (9 Dec 2026). The coach's sessions were laid over the rules' week each time it was
  shown, and every part (counting rides, the Watch, the page, re-planning) had to read both layers. One didn't: a
  threshold 3 × 9 ridden exactly as the Watch had it was counted against the rules' sweet spot, looked unridden, and
  the coach re-planned it as sweet spot 3 × 14 after the ride. Neelay asked whether the two layers could go. Now the
  week is saved as shown and is the only week: rides count against it, a ridden session never changes, and the rules
  and the coach only propose for what's still unridden. The rules stay the fallback.
- **The coach's follow-ups don't pile up** (7 Dec 2026: 20 of Neelay's 34 chat messages were check-ins). One
  check-in per ride for everything followed; nothing said when the numbers haven't changed; advice working three
  check-ins in a row is a habit, so the coach stops checking (done); advice not moving after three weeks closes with
  a nudge to ask what to change; new advice on the same measure replaces the old; at most 20 notes kept about the
  rider. And the answer written alongside saving advice stays in the reply (it was lost, leaving "I've saved that
  advice").
- **Recovery data goes to the AI coach** (24 Nov 2026, reversing 21 Nov): HRV, resting heart rate, Cardio Recovery
  and VO2 max, for the rider's own coaching only, under the personal-use setting (other riders agree first). Still
  never shown to other people, never on a shared card. Cadence (indoors, from the KICKR) is part of the guidance too.

## The four headline numbers (You)
- Reviewed 19 Nov 2026; Neelay chose to **leave them as they are** for now, with these known quirks:
  sustained power only moves on a new best 20 minutes in 120 days; efficiency's baseline came from one ride, so
  ordinary noise reads as below baseline; durability needs rides of 2 h or more, so never indoors, and its baseline
  and target were both 100, so its bar was full from day one. Proposed and declined: indoor durability from heart-rate
  drift at matched power on 90+ min trainer rides; "holding at 100%" instead of a bar.

## Name and look
- **The app is Rohv, made by Kova Labs** (1 Dec 2026). Kova Labs is the company, so the product's name can change or
  there can be more than one. Rohv: short, unusual, no app or company found by that name in quick searches; said like
  "rove". Weighed: people may type "Rove", and the silent h. Trademark (CIPO), domain and App Store name still to check.
  Icon "B7", chosen on the design canvas (https://claude.ai/artifact/ERf1NHfZ3Ly4ZoJTT6K6pq, page v9) over a climbing
  line (reads as a stock chart), a lettermark and contours: a road zigzagging up to the yellow summit, straight legs
  with round ends (curved hairpins were tried and turned down), turns on two lines that meet at the summit, each leg
  raised so the tops meet. Graphite, not cobalt: Neelay's phone is full of blue icons. The name in lower-case IBM Plex
  Sans semibold, set tight (over Instrument Serif), the app's own text face. No dots in the mark: the dot-matrix look
  stays for the numbers inside the app.
- **The app was Kova** (19 Nov to 1 Dec 2026). Finnish for strong (*kova kunto*: in top shape). Neelay wanted two syllables
  or fewer, made up or foreign to avoid trademarks, and likes how Strava works as a name (a foreign verb for the act).
  Tried first: Kado (felt "better than nothing" among his other icons), Orka (an Orka multi-sport training app exists),
  Spinta (still free in a quick search). Quick searches found no app called Kova; a KOVA trademark exists for physical
  sporting goods, not software. Check properly before going public.
- **KOVA also stands for Kilometres. Output. VO₂. Ascent.** (20 Nov 2026), sparked by Neelay's son explaining "meta" as
  "most effective tactic available". Ascend was tried for a day, then back to Ascent. Ascent is in the summit dot's
  yellow. About Kova: "Kova is Finnish for strong. It also stands for the four things we will help you build:", with
  Ascent = "Rise to the climb." (weighed against "Crush those hills" and "Reach your goals", which felt generic).
- **The icon is a symbol, not a letter**, like Strava's chevrons: "the climb", five columns of dots rising to a yellow
  summit on graphite. Tried on the colour ribbon, then the ribbon was dropped. Mock-ups:
  https://claude.ai/artifact/LcEQTiwpvgb7D6hy49uFr9.
- **The opening screen**: one yellow dot slides up the climb (redrawing the yellow per column didn't read as
  movement), then KOVA letter by letter, each rising and sharpening out of a blur, about 4 s in all (2 s was too
  quick), tap to skip. The meaning line under the name was dropped on 21 Nov 2026; it stays in About Kova. It fades itself out on its own
  opacity: a removal transition from the App's state jumped in one frame.
- **Cleaner screens** (20 Nov 2026): no big titles on the tabs and no buttons under the Efforts hero card, so content
  starts higher. The ride screen keeps Share and What you did.
- **The look is direction D** (13 Nov 2026, `docs/design.md`): porcelain, serif titles, Plex text, dot-matrix heroes,
  the collectible ride card.

## Base replaces Efficiency in the four numbers (14 Dec 2026)
Efficiency (watts or metres per heartbeat) and watts at zone 2 read the same engine, so the four numbers now carry
**Base**: watts at the rider's zone 2 heart rate on steady trainer rides (20 minutes or more in zone 2), the number the
Zone 2 page tracks. With no steady trainer ride in 56 days (spring and summer outside, no power meter), Base reads
km/h on flat, steady minutes outside at zone 2, and goal steps and the review never compare watts with km/h. Base is a
focus number for keeping up with the group, beating your roads, a first distance and all day. A goal set before Base
existed starts it from its first value after a ride since the goal began (Neelay: 124 W, aim 131), so gains count.
No separate "check ride" every 4 weeks: the plan's regular easy rides and the per-ride watts row do that job.
