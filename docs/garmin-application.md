# Garmin Connect Developer Program (Starter tier): Kova Labs' application

Form: https://www.garmin.com/en-US/forms/StarterGarminConnectDeveloperAccess/ (Neelay submits it himself).
**Submitted 1 Dec 2026**, asking for the Activity, Training and Courses APIs (not Health or Women's Health). Kova Labs registered with the Ontario Business Registry on 1 Dec (about 3 days to process).

| Field | Answer |
|---|---|
| Company | Kova Labs (Toronto, Ontario, Canada) |
| Website | https://kovalabs.ca |
| Privacy policy | https://kovalabs.ca/privacy |
| Terms / support | https://kovalabs.ca/terms, https://kovalabs.ca/support |
| Contact | Neelay's own address (the one on the site, set as `RIDE_CONTACT_EMAIL` on Fly) |
| App | Rohv, an iPhone app for cyclists (in testing; TestFlight, then the App Store) |
| Business model | Free while in testing; no ads, data never sold. A paid tier may come later. |
| Users | A handful of testers now; hoping for hundreds in the first year |
| APIs requested | Activity API (cycling activities, original FIT files), Training API (workouts to the Edge), Courses API (routes). Not Health API: Rohv reads no daily wellness data from Garmin (adding it later means updating the privacy page and CLAUDE.md's rules first) |
| Data used | Cycling activities only: route, time, distance, heart rate, power, cadence, climbing, calories. No health, sleep, steps or other activities. |
| Purpose | Merge each ride with the rider's other devices (Apple Watch, trainer) into one ride; ride cards, tallies, a training plan and coach for that rider only |
| Third parties | Fly.io (hosting and storage, Toronto); Anthropic (AI coach, only if the rider turns it on: derived ride numbers, never GPS, places or original files; no training on the data). No analytics, crash reporting or ad SDKs; notifications are local |
| Shown to others | Never, except a ride card the rider chooses to share (home area hidden) |
| Deletion | Disconnecting Garmin deletes all Garmin data and the token; deleting the account deletes everything |

## Short description (for a free-text box)

Rohv is an iPhone app for cyclists made by Kova Labs, a small studio in Toronto. It merges the data every device
records on a ride (a Garmin Edge's route and climbing, an Apple Watch's heart rate, a smart trainer's power) into one
ride, then shows the rider what it says about them: a ride card, tallies and bests, and a training plan that follows
their riding. We'd use the Activity API to bring each rider's cycling activities in automatically, as the original
FIT files, and later the Training and Courses APIs to send workouts and routes to their Edge. Garmin data is shown
only to the rider who owns it, never sold, never used to train AI, and deleted when they disconnect.

## The site
Served by the backend (`backend/site.py`, `backend/privacy.py`), live at https://kovalabs.ca since 1 Dec 2026.
Domain at GoDaddy: A `@` 66.241.124.108, AAAA `@` 2a09:8280:1::21e:7acc:0, `www` a CNAME to the main name; Fly
certificates for kovalabs.ca and www.kovalabs.ca (`fly certs check kovalabs.ca --app kova-backend`).
