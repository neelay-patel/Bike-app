# Rohv (Bike-app): context for Claude Code

Neelay's cycling app, **Rohv** (Kova until 1 Dec 2026; the company is **Kova Labs**; the repo, Xcode project and
bundle id are still Bike-app/RideApp). Built for himself
first, hoping for wide adoption; not a business (yet). He rides gravel and road around Toronto (previously London),
records every ride on a **Garmin Edge 840** and an **Apple Watch** (Cycling workout each time; iPhone on iOS 27), and
rides indoors on a **Wahoo KICKR** (power via the Watch; Zwift via Garmin). No power meter on the bike. He works in a
"vibe coding" style: short iterations, see results, adjust.

More detail lives in `docs/`: **`docs/repo-map.md`** (every module in detail, what's built), **`docs/decisions.md`**
(product decisions and why), and one doc per area (named below). Keep this file short; put detail there.

## The product idea
Existing apps keep one recording per ride and give thin, boastful summaries. Rohv:
1. **Merges every device's data into one ride**, field by field (Garmin route + climbing, Watch heart rate + calories,
   KICKR power). `docs/data-sources.md`.
2. **Tells the ride's story** in a beautiful, insight-led card. `docs/share-card.md`.
3. **Gives real post-ride value**, around what riders want: **ride faster, ride further**, fed by **more power** and
   **climbing faster**. `docs/app-and-insights-plan.md`.
4. **Coaches like a good coach**: the plan follows the riding (a week of jobs any fitting ride can do), and every
   rule serves growth first, then earned encouragement, then teaching why. `docs/train-method.md`.

Order of work (`docs/roadmap.md`): data from every source automatically (`docs/connectors.md`; direct integrations,
not an aggregator), insight and tallies, fun (`docs/fun.md`), training and coaching (`docs/coaching.md`: goals in the
rider's words, progress read from normal riding, an AI coach that explains while the engine calculates).

## Repo map (detail: `docs/repo-map.md`)
- `rideengine/` (stdlib only): `model.py` (`Recording` = one device, `Ride` = merged with `provenance`),
  `importers/` (FIT, GPX, Apple Health export, the app's recording JSON), `sources.py` (which source wins per field,
  `SOURCE_POLICY`; change rules here, not in merge code), `merge.py`, `clean.py` (car stretches, false starts),
  `places.py` (GeoNames, offline), `store.py`.
- `rideengine/analysis/`: `basics`, `climbs`, `fitness`, `records` (tallies, streaks, bests, ride notes), `features`
  (per-ride extract, versioned), `repeats` (routes, home loop, climbs as segments), `wellness` (`docs/recovery.md`; `fitness()`: is each number going the right way, weeks of 4-week averages),
  `effort` (sessions and phases), `headline` (the four numbers), `goals`, `plan` (training plan, .ics, .zwo),
  `train` (what kind of training a ride was, which session it counts as), `today` (today's session or rest),
  `feedback` (one thing to try after each ride), `zone2` (range, time in zone 2, drift check), `collection` (badges, ratings, binder),
  `profile` (the ride page's 30-second profiles, climbing so far), `simpower` (SIMULATED, prototyping only).
  `rideengine/worlds.py`: ride games' worlds from a virtual track (Zwift's New York on Central Park), for indoor cards.
- `rideengine/routes/` (`docs/routes.md`): GPX routes, our OSM map, the route check, FIT courses, our router, tuning,
  routes from a description. `rideengine/card/`: the ride card (`ride_card.py`), avatar, rider card.
- `backend/`: FastAPI service (SQLite in dev): `service.py`, `connectors/` (one per provider), `coach.py` and
  `coach_chat.py` (the AI coach: ride words, and the coach you can ask), `insights.py`
  (`docs/insights.md`), `app.py` (HTTP API), `crypto.py`, `site.py` (Kova Labs' site at https://kovalabs.ca: home, terms, support; privacy in `privacy.py`; Garmin application: `docs/garmin-application.md`). Dev data in `data/backend/`. Rides' and recordings' JSON is stored compressed (`db.pack`/`unpack`); each
  ride also has a small `brief` the ride list reads (bump `service.BRIEF_VERSION` if `describe()` changes).
- `ios/RideApp/`: the iPhone app (SwiftUI, iOS 17+, `com.neelaypatel.rideapp`). Tabs (27 Nov 2026): Efforts,
  Coach (plan and the coach you can ask, `TrainView.swift`), You (collection; one Settings page behind the gear, sources first, with the version and build), Routes.
  Ride page profiles: `RideProfileView.swift` (GET /v1/rides/{id}/profile). Tab marks: `TabIcons.swift`. Fitness weeks of dots (You), "How was your ride?" (Efforts), recovery today (Coach): `FitnessView.swift`. `Rohv.swift` (mark, opening screen, About), `Theme.swift` (copies `design/tokens.json`; a test checks),
  `Motion.swift`, `Celebrations.swift` (a new ride's biggest moment, full screen). Setup: `ios/README.md`. App icon: `swift scripts/make_icon.swift <AppIcon.png>`.
- `design/tokens.json` + `docs/design.md`: the look (direction D). `tests/`: synthetic tests always run; tests on
  Neelay's own files skip when `data/` is absent.

## Rules
- **Never commit personal data.** Ride files, the Apple Health export and anything derived live in `data/`
  (git-ignored). Tests that need them must skip when absent.
- From Apple Health, read **only**: cycling workouts with their route, heart rate, calories and distance, and
  **power, cadence and speed** from a sensor paired with the Watch during them; heart rate in the **3 minutes after**
  each ride; and **VO2 max, HRV (SDNN), resting heart rate and Cardio Recovery**. Never sleep, other workouts, or
  anything else. Recovery data (`metrics`) is **never shown to other people**, whatever `SOURCE_POLICY` says.
- **Strava is not a data source** (its terms bar AI use and showing a user's data to others).
- Prefer device totals (barometric climbing, moving time, wearable calories) over GPS-derived ones. Record where every
  value came from. Calories: the wearable wins, then energy from measured power, then the head unit.
- **Simulated power must always be labelled** (SIM) and never feed real totals (calories, load).
- **Indoor km and climbing count** in every tally, streak, Everest and month total, split out as `indoor`. Bests and
  single-ride badges stay road rides; no separate indoor bests or virtual segments. Only climbing a ride game reports
  counts, never invented from ERG power. Average power is over pedalling time (zeros left out), as Zwift shows it.
- Python 3.11+, standard library only for the engine. pytest for tests.
- Request only the data a ride needs from every provider, keep the original files, and delete a provider's data when
  the rider disconnects it.
- Garmin's personal API key is for Neelay's own account only; other riders sign in with Garmin (Connect Developer
  Program, Starter access, approved 2 Dec 2026: `backend/connectors/garmin.py`, push only, no history). Garmin's
  documents are confidential: they stay in `data/garmin-docs/`, never committed or quoted in public pages. Garmin's
  brand rules: wherever Garmin data shows (ride views, cards, shared images, insights built from it), say
  "Garmin [device model]" near the title, or "Garmin" when the model isn't known.
- Throwaway test servers run on a **copy** of `data/backend/`, never the real one. Before deleting rides in a copy,
  rewrite its relative `raw_path`s, or the real raw files get deleted.
- **The real data lives on Fly.io since 23 Nov 2026** (`kova-backend`, Toronto, disk `kova_data` at `/app/data`).
  The Mac's `data/backend/` is a backup as of that day, no longer updated: run backend commands on the host (see
  Commands), and take test copies from the host when they need current data. Secrets (`RIDE_SECRET_KEY`,
  `ANTHROPIC_API_KEY`) are only in Fly's secret store.

## Commands
```
python -m pytest -q
python -m rideengine import data/*.fit data/*.gpx data/*.json --apple data/export.zip --since 2025-01-01
python -m rideengine rides | show <ride_id> | trends | you
python -m rideengine card <ride_id> --config examples/card_durham_forest.json --power
# .venv is Python 3.13 (uv-managed, ~/.local/share/uv/python). Apple's /usr/bin/python3 (3.9,
# LibreSSL) can't do TLS 1.3, which Garmin requires. Rebuild: <python3.13> -m venv .venv
.venv/bin/pip install -r requirements-backend.txt
python -m backend create-user                       # dev user + bearer token
python -m backend connect-garmin --user 1 --since 2026-10-01
python -m backend rides --user 1
python -m backend rebuild --user 1                  # re-merge stored rides after an engine change
python -m backend you --user 1                      # same, from the backend (GET /v1/you)
python -m backend rebuild-insights --user 1         # rework routes, climbs, notes (keeps custom names)
python -m backend set-tz --user 1 America/Toronto
python -m backend ai --user 1 on|off|status         # the AI coach (personal use; key in ~/.config/kova/), spend
python -m backend build-map data/osm/ontario-latest.osm.pbf   # our own map for the route check (Geofabrik extract)
python -m backend card --user 1 <ride_id>
python -m backend compact                           # compress stored rides and recordings (backs up the database first)
python -m backend serve                             # API docs at http://127.0.0.1:8000/docs
# The backend is hosted on Fly.io (docs/hosting.md): https://kova-backend.fly.dev. After a backend change:
~/.fly/bin/fly deploy --app kova-backend --ha=false --remote-only
curl -s -o /dev/null -w '%{http_code}' https://kova-backend.fly.dev/health   # 200 after every deploy; packages pinned in requirements-host.txt
~/.fly/bin/fly logs --app kova-backend
~/.fly/bin/fly ssh console --app kova-backend -C "sh -c 'cd /app && python -m backend rebuild --user 1'"   # any backend command, on the host
scripts/mac-server.sh install|uninstall                 # the old Mac server (retired 23 Nov; its data is a backup)
```

## Verified numbers (for sanity checks)
- Durham Forest, 3 Oct 2026 (Garmin FIT + Apple Watch): 68.7 km, 1,139 m, 3:55 moving, avg HR ~144, max 173,
  1,973 kcal (Apple active). Same via the Garmin personal API.
- Scugog loop, 19 Oct 2026: 104.3 km, 850 m (Garmin barometric; the GPX track says 633 m), 4:25 moving, avg HR 142,
  max 170, 2,463 kcal.

## Where things stand (21 Nov 2026; detail in `docs/repo-map.md`)
On Neelay's iPhone, all pushed to origin/main:
- **Data:** Garmin (personal key), Apple Health (rides, recovery), KICKR power via the Watch, Zwift via Garmin. New
  rides arrive on their own: the server polls Garmin every 15 min; the app sends Watch rides and asks for a check
  each time it opens. The backend is hosted on Fly.io (Toronto) since 23 Nov, so rides arrive from anywhere.
- **Rohv** (1 Dec, was Kova): name in lower-case Plex Sans, icon B7 (a road zigzagging up to a yellow summit, on
  graphite), opening screen (the road draws, the summit lands, "rohv" rises), About Rohv. Trademark, domain and App
  Store name not yet checked.
- **Efforts:** new efforts lead as their full ride card, this month in one line, today, "Every ride adds up", then the collection at the foot (both back from You, 12 Dec).
- **Train** (replaced Plan, 21 Nov; the method `docs/train-method.md`, build steps 1-6 done 23 Nov): the plan
  follows the riding. A week is a set of jobs (punch, top end, hold, long, easy) any fitting ride can do, counted
  whatever the workout and the day; partly done leaves the rest open; sessions grow from the evidence; the week
  re-plans after every ride (leftovers join a planned ride, what doesn't fit is let go) and says so in a "Moved:"
  line. Today picks the session or rest with the job's shape for any workout; each ride says what it did, what's
  left, one thing to try, what it did well and why the work works (research: `docs/training-science.md`, to be
  reviewed by a coach). The Sunday review proposes next week's changes by fixed rules, checked by the engine;
  bigger ones wait for the rider's OK. Following a session without the phone: spoken cues with a lock-screen
  countdown, or the session on the Apple Watch. Indoors or out is always the rider's choice. Words:
  `docs/train-words.md`.
- **You:** rider card, the four headline numbers, fitness and recovery, badges, bests, home loop.
- **Routes:** check a GPX, tune it, the Route Generator (describe a ride, now with a climbing target), send to Edge.

## Next steps (Neelay's order, 24 Nov 2026; detail: `docs/roadmap.md`)
Always: **live with Train**, adjusting from real use. (The paid Apple Developer Program is active since 30 Nov 2026: the
phone's profile now lasts a year, to 1 Dec 2027; no more weekly reinstall.)
1. **Heart rate and zone 2** (built 24 Nov; `docs/train-method.md` "Zone 2"): live with it, and check the range
   against the zone 2 on Neelay's Watch. Goal: keep up with the fast group by 1 May 2027.
2. **A riding coach you can ask anything** (built 24 Nov, `backend/coach_chat.py`, `CoachView.swift`; mock-up
   https://claude.ai/artifact/NfUMesPF1vjx24mvQXEenB): advice first, from read-only tools over all your riding, plan,
   goal, recovery and cadence; numbers checked; advice followed up after every ride; plan changes wait for OK.
   Live with it, and read the questions asked (`coach_chat`) before adding chart types (`docs/train-tab.md` step 6).
3. **A coach reviews `docs/training-science.md`** (each reference checked): Neelay arranges it.
4. **Garmin integration**: workouts to the Edge, Courses API for routes.
5. **Other riders and TestFlight** (`docs/hosting.md`) once Apple sorts out the developer account: Sign in with
   Apple, delete account, Garmin Starter tier, privacy policy, Rohv trademark check. TestFlight is live (0.1 (1), 2 Dec;
   `ios/README.md`). The AI coach is opt-in (2 Dec): off until the rider agrees to `coach.CONSENT` (setup, Settings,
   Coach tab), $5 a rider a month at most; never turn it on for a rider from the server.
6. **A fun engagement model**, then bring prizes back (`PrizeShelf` in `YouView.swift` is kept). Idea from Neelay's
   son: "meta" (most effective tactic available) for the one thing to work on next.
Later: routes (scenery, better starts, people to ride with; `docs/routes.md`); more sources (Wahoo, Whoop, Oura,
Google Health, Hammerhead; read each provider's terms, fill `SOURCE_POLICY`).

## Linked work in claude.ai (Project "Cycling app")
- Share card canvas: https://claude.ai/artifact/6vEqXrfwo3ozkCh8byzDin
- Ride Trends dashboard: https://claude.ai/artifact/Tu5CgKUFQ84t6EsheDeLey
- Goal setting flow (mock-up, approved 15 Nov 2026): https://claude.ai/artifact/JCQyTJQ5XDZi9gvpCkXXcB
- Name and icon mock-ups (19-20 Nov 2026): https://claude.ai/artifact/LcEQTiwpvgb7D6hy49uFr9
- Train tab mock-up (21 Nov 2026): https://claude.ai/artifact/PqSSKTSmCHpzt5V63k8io2
- Coach mock-up (24 Nov 2026): https://claude.ai/artifact/NfUMesPF1vjx24mvQXEenB
