# Repo map: the detail behind CLAUDE.md

CLAUDE.md keeps one line per module and a short list of what's built; this file has the detail (what each
module does, the APIs, the design choices and their dates). Decisions and the reasons for them are in
`docs/decisions.md`. Update this file when a module changes; keep CLAUDE.md to the one-line version.

## Modules in detail
- `rideengine/model.py`: canonical format. `Recording` = one device's view; `Ride` = merged, with `provenance`.
- `rideengine/importers/`: `fit.py` (dependency-free FIT decoder), `gpx.py`, `apple_health.py` (streams export.zip, keeps only cycling workouts + heart rate during them), `recording_json.py` (the exchange format the iPhone app uploads: `asdict(Recording)` + `"format": "rideengine.recording/1"`).
- `rideengine/sources.py`: which source wins for each channel/total, and `SOURCE_POLICY` (may a source's data feed AI / be shown to others; unreviewed = no). Change rules here, not in merge code.
- `rideengine/merge.py`: group recordings by time overlap, merge onto the bike computer's timeline.
- `rideengine/places.py`: towns/villages the route passes, offline from GeoNames (data/geo/, git-ignored; `python -m rideengine.places --download` then `--download CA`). Stops of 10+ min rank first. Credit GeoNames (CC BY 4.0).
- `rideengine/clean.py`: leaves out stretches that weren't riding (bike computer left on in a car: sustained >65 km/h, cut between the surrounding long stops). Merge then redoes the affected totals and lists the cut in `Ride.excluded`. `hidden_reasons()`/`visible()` mark false starts and empty recordings (kept, but left out of lists and trends).
- `rideengine/store.py`: JSON file store under `data/store/` (keeps all recordings, rebuilds rides). Placeholder for a real DB.
- `rideengine/analysis/`: `basics` (moving time, stops, summary), `climbs` (detect + match across rides), `fitness` (efficiency, TRIMP, fitness/fatigue), `records` (tallies, streaks, personal bests, and each ride's rule-based notes such as "your longest ride yet", worked out as of the ride's date), `features` (what each ride contributes, extracted once: totals, grid cells, detected climbs), `repeats` (repeated routes incl. the home loop, and repeated climbs timed between fixed start/finish points like segments, named from GeoNames; works incrementally on stored features), `wellness` (heart-rate recovery after rides; HRV, resting HR and VO2 max against the rider's own usual range; see `docs/recovery.md`), `simpower` (SIMULATED power, prototyping only).
- `rideengine/analysis/effort.py` (18 Nov 2026): Rides became **Efforts** in the app. An effort is a session: the real
  ride with its false starts folded in (indoor too: a trainer session under 5 min next to a longer one), other rides of
  the same kind in the same outing as parts, and phases read from the samples: warm-up, structured workout (steady
  blocks held within a few watts = trainer in ERG), own riding with harder pushes (power, or torque at held power =
  indoor climbs), pauses, cool-down, heart rate at matched power early vs late, climbs. Rule-based lines; an AI may
  retell them later, only from these numbers. API `GET /v1/efforts/{any ride id}`; `/v1/rides` items carry `effort`.
- `rideengine/analysis/headline.py`: the four headline numbers on top of You (17 Nov 2026): sustained power (FTP),
  punch (best minute), base (watts at zone 2 over the last 4 weeks of steady trainer rides, as the Zone 2 page's last
  column; with no steady trainer ride in 56 days, km/h on flat, steady outdoor minutes at zone 2, `zone2.flat_hist`;
  replaced efficiency 14 Dec 2026, and a running goal's new Base starts from its first value since the goal began) and
  durability (late vs early efficiency on 2 h+ rides). Targets come from the goal and are kept with it (fixed baseline);
  the goal's markers are these four, nothing route-specific.
- `rideengine/analysis/goals.py`: the coaching engine's goals: options in the rider's words, seasons, the reveal (solo pace, drafting estimate, what to build), markers read from ordinary riding (rating, home loop speed at the same heart rate, climb, power curve). API `/v1/goals/options|preview|current`. See `docs/coaching.md`.
- `rideengine/analysis/plan.py`: training plans: zones (FTP and heart-rate reserve), the workout library (intervals with counts, durations, targets), the plan to the goal (phases, easier weeks, rider's days and times, season), calendar feed (.ics) and Zwift (.zwo) export. API `/v1/plan…`, feed `/calendar/<secret>.ics`. App: the plan ahead, opened from the Train tab.
- `rideengine/analysis/train.py` (21 Nov 2026, `docs/train-tab.md` step 1): what kind of training each ride was (surges, sweet spot, threshold, VO2, endurance, long, easy, mixed) from 30 s power (heart rate when there's no power), with the reason in plain words; and which planned session each ride counts as, by what it contained, whatever the day (best total fit). Facts stored once in features v10 (`work`). The plan view's `counted`, `rides`, `extra` and `open` status; `PUT`/`DELETE /v1/plan/rides/{id}/counts-as` moves a ride (table `plan_matches`).
- `rideengine/analysis/today.py` (step 2): today's session or rest from the week's open sessions (the plan's dates a guide), recent riding and recovery; no hard days back to back, rest after 3 riding days if the week allows, never more than 4; what's next in words; sessions moved. `rideengine/analysis/feedback.py`: one constructive thing to try per ride (cadence, pacing, easy days too hard, fuelling, warm-up) and what a ride added (load, new bests). API `GET /v1/train/today`, `/v1/train/week`, `/v1/train/rides/{id}`.
- The coach's messages (step 4): `GET /v1/train/inbox` (after a ride, a plan change, the Sunday review; the morning brief to schedule, 06:00 or the rider's own time), never recovery numbers; the app's `CoachNotifications.swift` posts them as local notifications (Health background delivery, background refresh, app open) and routes taps to Train.
- `backend/coach_chat.py` (step 6, 24 Nov 2026): the coach you can ask anything. Read-only tools over the rider's data (`Tools`, `Rider`, `MEASURES`), the number check on measured claims (`check_answer`), answers on a worker thread with progress (`coach_chat` table), advice followed up after each ride (`coach_advice`), plan changes proposed and confirmed (`coach_actions`, checked by the engine twice), memory (`coach_memory`), daily and weekly coaching allowances shown as a share used (`GET /v1/coach/usage`, `CoachUsageView`). `GET /v1/coach`, `POST /v1/coach/ask`, `GET /v1/coach/messages`, `/v1/coach/knows`, `/memory/{id}`, `/advice/{id}`, `/actions/{id}`, `/new`. App: `CoachView.swift` (Coach screen, `CoachCard` on Train, "Ask your coach about this ride", charts drawn from the engine's numbers, `CoachKnowsView`). Debug builds take `KOVA_DEV_SERVER`/`KOVA_DEV_TOKEN` from the launch environment (simulator testing).
- `rideengine/analysis/coachplan.py` (7 Dec 2026): the coach plans the week, the engine referees. `library()` (the
  workouts and what each level asks), `limits(ctx)`, `check(plan, ctx)`, `apply`. Backend: `service._coach_week`
  (applies the stored plan in `plan_view`, asks for a new one when the facts change), `_coach_ctx`, `_coach_facts`,
  `warm_coach_plans` (hourly, in the poll loop); stored in the plan as `coach[week_start]`; the coach's watts override
  the rules' in `_plan_context` (`aim.by == "coach"`). `Coach.plan_week` (adaptive thinking, structured output, one
  retry with what a plan broke).
- `backend/coach.py` (step 5): the AI coach. Facts packet per ride (`service._story_facts`) -> Claude Sonnet 5.5 (Opus 5.5 until 24 Nov 2026) writes a headline and the WHAT IT MEANS story (structured JSON); number check, saved by input hash (`coach_texts`), background writing, cost log (`coach_usage`), personal-use gate (`users.ai_personal`, `python -m backend ai`). How a ride felt: `PUT /v1/train/rides/{id}/feel` (`ride_feel`), used by `today.plan_today`.
- `rideengine/analysis/pacing.py` (26 Nov 2026, `docs/train-method.md` "Short of the target"): a session's steady reps found in the ride's power, each read against the targets it was ridden to (minutes under, started low, faded, dipped, cadence), and one thing for next time; used by `train.against`, so the ride note shows it for counted and partly done rides. A hard ride that felt easy but was under its targets keeps the watts (`ride_feel.under`).
- `rideengine/analysis/zone2.py` (24 Nov 2026, `docs/train-method.md` "Zone 2"): the rider's zone 2 range (heart rate reserve, or their own: `users.zone2`, `PUT /v1/me`), each ride's moving seconds at each heart rate and a steady ride's drift (features v13: `hr_hist`, `z2_drift`), the split in/above/below, watts at zone 2 from steady stretches (by ride against the 4 weeks before, by week as dots, by month), the drift check, and the words. API `GET /v1/train/zone2`; `zone2` on the ride note and the week. App: `Zone2View.swift` (the ride card, the week card on Train, the Zone 2 page and setting your own range). Endurance sessions are now Zone 2; the Watch uses heart rate as the ceiling on zone 2 steps.
- `rideengine/analysis/collection.py`: the fun bucket's numbers: badges, rider ratings out of 99, season binder, holo rule. `rideengine/card/avatar.py` (avatar drawn in code from parts), `rider_card.py` (you as a trump card). See `docs/fun.md`.
- `rideengine/routes/`: planned routes (17 Nov 2026, `docs/routes.md`): `route.py` (GPX routes), `osm.py` (OpenStreetMap
  roads and stops along a route: our own map first, `data/osm/map.sqlite3` built by `python -m backend build-map
  data/osm/ontario-latest.osm.pbf` (`backend/mapdata.py`, pyosmium; Geofabrik extract), else cached Overpass tiles; surface classes paved/gravel/rough/trail/singletrack/unknown,
  never guessed), `check.py` (the route check: surfaces, singletrack, stops and refuel gaps, busy roads, straights, climbs,
  time at the rider's pace, cue sheet, verdict), `course.py` (FIT course with course points for the Edge, GPX), and tuning: `router.py` (our own bike router
  on the local map, gravel-aware costs), `elevation.py` (Terrarium elevation tiles, cached in data/dem/), `tune.py`
  (new start, add a stop, shorter/longer; each change a version you can undo), and routes from a description
  (18 Nov 2026): `request.py` (the rider's words to a request, rule-based: loop, one way, there and back) and
  `generate.py` (up to three routes on our map, scored, each saved as a checked course); `gravelmap.py` (where the gravel is: offers better starts when a gravel loop from home can't be one). The check picks a few rest stops (`rest_stops`), not every café. Backend `/v1/courses` (+ `/plan`, `/tune`, `/undo`, `/options`); app:
  Routes tab with Describe a ride and a Tune it card.
- `rideengine/card/`: `ride_card.py`, the collectible ride card in the chosen look (D), from a Ride (privacy zone around home, local or Google fonts).
  Redone 19 Nov 2026: name strip, the route map on blue (outdoors only), the numbers in dot-matrix on graphite, the colour
  ribbon, the headline on sand. Indoors there's no map or power trace (Neelay: it told him nothing); the app's indoor icon
  (SF Symbol `figure.indoor.cycle`, swapped in by `CardRenderer.embedFonts` for `indoor-mark.png`) sits in the panel's corner.
  360 wide and as tall as it needs (indoor cards are shorter; the app measures each); long names shrink to fit. `make_card.py` is the older graphite card (prototype). Served at `GET /v1/rides/{id}/card` and shown at the top of each ride in the app, with Share (asks first when a source isn't cleared for sharing). `python -m backend card --user 1 <ride_id>`.
- `design/tokens.json` + `docs/design.md`: the look (direction D, 13 Nov 2026). The app's `Theme.swift` copies the tokens (test checks they match); fonts bundled in `ios/RideApp/RideApp/Fonts/` with their licences.
- `rideengine/__main__.py`: CLI (`python -m rideengine import|rides|show|trends|card`).
- `backend/`: hosted service (FastAPI; SQLite in dev, Postgres later). `service.py` (users, connections, sync, upload, re-merge by time window), `connectors/` (one module per provider on `base.Connector`; `__init__` lists all seven with status), `insights.py` (stored, incremental insights: features per ride, routes, climbs, laps, attempts, notes; background refresh; see `docs/insights.md`), `app.py` (HTTP API; home is the one the rider set in Settings, else where most of the past year's rides start: `Backend.home_point`, used for routes from home, the home loop, local times and the card's privacy zone), `crypto.py` (credentials encrypted at rest), `site.py` (Kova Labs' website, 1 Dec 2026: `/`, `/terms`, `/support` and `/fonts/*` in one layout with `privacy.py`'s `/privacy`; fonts self-hosted in `site_fonts/` with their OFL licences; the contact address comes from the Fly secret `RIDE_CONTACT_EMAIL`; served at https://kovalabs.ca, GoDaddy DNS to Fly certificates), `__main__.py` (dev CLI). Dev data in `data/backend/`. Dependencies in `requirements-backend.txt`; the engine itself stays stdlib-only.
- `ios/RideApp/`: iPhone app (SwiftUI, iOS 17+, `com.neelaypatel.rideapp`), styled in look D (porcelain, serif titles, Plex text, dot-matrix hero numbers, real halftone elevation profile). Apple Health connector (HealthKit permission, history import, anchored sync, background delivery, upload), Efforts (18 Nov 2026: new efforts since you last looked lead as their full ride card, swipeable; tap it for the ride, with Share and "What you did"; this month in one slim line; then "Your collection": every effort's mini card by month, older years folded, holo for personal bests, empty slots for missed weeks, or a list; `CollectionView.swift`), You (top to bottom: the rider card (top trumps) with Share and avatar, the four headline numbers with goal targets, fitness and recovery, badges, personal bests, all-time tallies, this year, the home loop; prizes put away until there's an engagement model; the season binder and "Lately" are gone, folded into Efforts; the bike builder was dropped 30 Nov 2026). `Rohv.swift`: the mark, the opening screen and Settings > About Rohv. No big titles on the tabs (20 Nov). One status line at the top of each tab (`StatusLine`, `Problem` in `RideApp.swift`): checking, out of reach (grey), or a real problem (red). Routes tab with the Route Enhancer; Connections, dev login (server URL + token). Setup: `ios/README.md`.
- `tests/`: `test_engine.py` and `test_recording_json.py` (synthetic, always run), `test_backend.py` (mocked Garmin; skips without backend deps), `fitwriter.py` (tiny FIT writer for tests), `test_real_rides.py` (skips unless Neelay's files are in `data/`).

## What's built, in detail (as of 20 Nov 2026)
Built and on Neelay's iPhone (all pushed to origin/main):
- **Data:** Garmin personal-key connector (matches the verified numbers, 13 Nov); Apple Health (185 Watch rides,
  heart rate after rides, 2 years of HRV/resting HR/VO2 max, 14 Nov); KICKR power read via the Watch (17 Nov).
  Zwift via Garmin works (19 Nov): "Zwift (via Garmin)" with its climbing and virtual route (Watopia).
- **Rohv** (1 Dec): the app's name since 1 Dec, made by Kova Labs (see `docs/decisions.md`). Icon "B7": a road
  of four straight legs with round ends, narrowing as it climbs to a yellow summit, on graphite (`swift
  scripts/make_icon.swift <AppIcon.png>`; the same drawing is `RohvMark` in `Rohv.swift`). Opening screen: the road
  draws leg by leg, the summit lands with a ring, then "rohv" in Plex Sans rises letter by letter.
- **Kova** (19-20 Nov, until 1 Dec): the app's name on the phone (Finnish for strong; quick searches found no app of that name;
  Kado and Orka were tried first). Icon: "the climb", five columns of white dots rising to a yellow summit on
  graphite (`swift scripts/make_icon.swift ios/RideApp/RideApp/Assets.xcassets/AppIcon.appiconset/AppIcon.png
  --no-ribbon`). KOVA also stands for **Kilometres. Output. VO₂. Ascent.** (Ascent in the summit's yellow; Ascend
  was tried and dropped). Opening screen at launch (`Kova.swift`): one yellow dot slides up the climb column by
  column to the summit, then KOVA and the meaning, about 4 s, tap to skip, then it fades itself out (a removal
  transition from App state jumped in one frame); graphite launch screen (`LaunchBackground` in `Config/Info.plist`)
  so there's no white flash. Settings > About Kova: "Kova is Finnish for strong. It also stands for the four things
  we will help you build:", Ascent = "Rise to the climb." Mock-ups: https://claude.ai/artifact/LcEQTiwpvgb7D6hy49uFr9.
  Check the trademark before going public.
- **Efforts** (18 Nov): sessions with false starts folded in and phases read from the samples. Indoor km and climbing
  count in every tally, streak and Everest, split out as indoor (19 Nov; All Time shows outdoors/indoors). The tab:
  new efforts since you last looked lead as their full ride card (swipeable; tap it for the ride, with Share and
  "What you did"; no buttons under it since 20 Nov), this month in one slim line, today's line, the question about
  the newest ride, then "Every ride adds up" (all time, the tallies, this year so far) and, at
  the foot, "Your collection" fanned (every effort's mini card by month when opened), both back from You on 12 Dec 2026.
- **Ride card** (redone 19 Nov): dot-matrix numbers on graphite with the colour ribbon, the map on top outdoors, the
  indoor icon (and Climbed, when a ride game reports it) indoors. The collection's small cards match: route on blue;
  indoors on pale blue (cobaltSoft, 20 Nov; wine felt harsh) with Zwift's virtual route and world, else the
  session's power or heart-rate shape (`features.trace`). The ride screen: "What you did" has a titled Power (or
  Heart rate) chart with the session's phases, then the Elevation profile for outdoor rides.
- **You tab** (18 Nov): the rider card (top trumps) first with Share and avatar; then the four headline
  numbers with goal targets (known quirks, left as they are: sustained only moves on a new best 20 min;
  efficiency's baseline came from one ride; durability needs 2 h+ rides, so never indoors, and its bar was full
  from day one; since 12 Dec the goal card says the gain in km/h and its ⋯ menu raises a passed aim), fitness and
  recovery (the fitness card left Efforts, 12 Dec), badges, bests, home loop. Prizes are put away (code kept).
  **Train tab** (21 Nov 2026, `TrainView.swift`): today's session or rest, what's next, the latest ride's note (one thing to try), the week as counted, the goal; the plan ahead (calendar feed, Zwift export) from its calendar icon.
- **Bigger moments** (13 Dec, `Celebrations.swift`): a new ride's biggest win plays full screen before the new-ride
  card: the goal card (aim passed), Summit (goal number up), Bloom (badge), Ribbon (climb PR); `docs/fun.md`.
- **Motion** (19-20 Nov, `Motion.swift`): dot-matrix numbers count up (headline numbers, tallies, month strip); a new
  effort's card springs in with a sheen; when new rides arrive, the all-time tallies slide up from the bottom and count
  on. "New" is tracked by start time, not ride id (ids change when the server re-merges a Watch ride with Garmin's).
- **Cleaner screens** (20 Nov): no big title on any tab (content starts at the top; Plan keeps its week and goal
  line, Sources its settings gear). One status line at the top of each tab: checking for new rides, out of reach
  (grey, with when data last loaded), or a real problem in red that says what to do.
- **Routes:** the Route Enhancer: check a GPX (surfaces, singletrack, busy roads, rest stops, time, cue sheet), our
  own Ontario map, send to the Edge (FIT course), tune it (shorter/longer, add a stop, start elsewhere, undo), and
  **describe a ride** (loops, one way, there and back; addresses via Apple Maps; "not much gravel near home" offers
  better starts).
- **Home:** set in Settings, else where most of the past year's rides start.
- **New rides arrive on their own** (18 Nov): the server pulls Garmin every 15 min (`Backend.start_polling`), and the
  app, each time it opens, sends new Watch rides and asks the server to check Garmin (`POST /v1/refresh`). Needs the
  phone on the home Wi-Fi until the backend is hosted. The Mac's server runs as a login service
  (`scripts/mac-server.sh`), so it survives sessions ending and restarts itself.
