# Onboarding a new rider (assessment, 30 Nov 2026)

What a brand-new rider meets today, from first launch to first insight, and what to build so a few friends
can use Kova through TestFlight. The detail behind each line is in the code references.

## Where it stands
A new rider can't get in on their own: there is no sign-up and no server address built in. With a token made
by hand (`python -m backend create-user`), an **Apple Watch** rider gets a lot on day one (two years of rides and
recovery). A **Garmin-only** rider gets little: Garmin for other riders (their own sign-in, rides pushed to us)
isn't built and needs Garmin's approval. A rider with **neither** gets nothing, since Kova doesn't record rides itself.

| Step | Today | Gap | Size |
|---|---|---|---|
| First launch | Opening, then a "Development server" form (`SettingsView.swift`) | No sign-up, no Sign in with Apple; Mac and Wi-Fi wording | S interim, M |
| Apple Watch | Works; the import is two sheets deep and runs only while the app is open | Guided connect; an import that resumes; 2 years back by default (today 1 Jan 2025) | M |
| Garmin | Personal key only (the developer's) | Garmin sign-in for other riders; hide the personal-key card | L, S |
| First minutes | Empty states on every tab | No first-run questions (name, goal, zone 2); thin screens without history | M |
| AI coach | Off for new riders (switched on by command) | Consent, a check per source, a total cap across riders | S-M |
| Account | Disconnecting a source deletes its data | Delete account, privacy policy, export | M, S, S |
| Server | One machine, one SQLite lock | A test that riders can't see each other's data; rebuilds over all users; Litestream backups | S each |

Needs some history before it says anything: ride notes (5 earlier rides), routes and climbs (3 repeats),
recovery (14 days), goal pace (3 flat rides), zone 2 (resting heart rate from Apple Health). Route planning,
tuning and place names are Ontario-only.

## Build order
**Must-haves for a first TestFlight round with a few Toronto friends who ride with an Apple Watch:**
1. Apple Developer Program and a TestFlight build (90-day builds; the weekly reinstall ends).
2. Production defaults: `https://kova-backend.fly.dev` built in, the dev form behind a hidden switch, the Mac
   wording rewritten, the local-network permission dropped.
3. Sign in with Apple: the backend checks Apple's token and finds or creates the rider by `users.apple_sub`;
   the phone keeps its Apple Health sync state per account.
4. A first-run flow: welcome, sign in, connect Apple Health (two years back), name, an "importing" screen, then
   the first ride card. Goal and zone 2 offered, not required.
5. A history import that carries on after the app is closed.
6. Delete account (every table and the raw files), and the test that one rider can't read another's data.
7. A privacy policy page (also asked for by TestFlight's beta review).
8. Hide the Garmin personal-key card from other riders. AI stays off for friends until there is consent,
   a check per source and a total cap.
9. Ops: rebuilds over every user; Litestream backups.

**Can wait:** Garmin sign-in for other riders (apply to Garmin now), data export, Postgres and a job queue,
maps beyond Ontario, a domain, push notifications.

## Built, 30 Nov 2026
- **Server:** Sign in with Apple (`backend/auth_apple.py`: Apple's signature, this app's bundle id, not expired;
  `POST /v1/auth/apple` makes one account per Apple ID, or links it to the account already signed in);
  `DELETE /v1/me` (every table with the rider's rows, their files, then the account); the Garmin history file
  (`POST /v1/imports/garmin`, streamed to disk, nested zips unpacked to disk, cycling FITs only, each kept as the
  original; `GET` for progress; connector `garmin_file`); `/privacy` (`backend/privacy.py`; contact address from
  `RIDE_CONTACT_EMAIL`); Garmin's personal key offered to the owner only (`RIDE_OWNER_USER_ID`, default 1).
  Tests: `tests/test_onboarding.py`, including that riders can't read each other's rides.
- **App:** `Onboarding.swift`, the six screens of the canvas's "Eighth pass"; Kova's server built in (Settings ›
  Developer for another); Sign in with Apple (entitlement added); Settings › Your account: link to Apple ID (for
  accounts that began with a developer token), privacy, sign out, delete account; a rejected sign-in goes back to
  the welcome; Apple Health's history import resumes at the next launch and keeps going briefly in the background;
  this phone's Apple Health state is forgotten when another account signs in. Debug builds: `-onboardingStep N`.
- **Not yet:** Garmin sign-in (Starter tier; waiting on Garmin's approval), TestFlight, AI consent and a total cap.

## Reworked, 2 Dec 2026 (setup-flow page: https://claude.ai/artifact/PrwsqfW7vJRSsq26mbQnwS)
- **Seven steps:** welcome ("Your riding, in full colour.", fading in once the opening has gone; `openingDone`),
  **All your effort, together** (new: what each device caught, joined up), devices, connect (Garmin Connect sign-in
  as in Settings), import, make it yours ("your rider", never "avatar"), the coach (opt-in; its words are
  `coach.CONSENT`, a new `wording` id whenever they change). The old "first card" step is gone.
- **Goal invitation** (`GoalInvite` in `GoalFlow.swift`): once, the first time a rider without a goal opens Coach
  or You (`goalInvite.shown`).
- **Voice:** friendly and a little playful, every fact kept; data should feel like a superpower, never clinical.
- **Opening, every launch:** the tagline arrives under "rohv" (`RohvTagline` in `Rohv.swift`, shared with the welcome).
- **The app's product name is Rohv** (Rohv.app, so iOS's own prompts say "Rohv"); the code module stays `RideApp`
  (`PRODUCT_MODULE_NAME`), and the bundle id is unchanged.
