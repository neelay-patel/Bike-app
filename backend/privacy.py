"""Rohv's privacy policy (GET /privacy), in plain words. Keep it true to CLAUDE.md's rules on what is read
from each source; change both together."""
import html
import os

UPDATED = "30 November 2026"
CONTACT = os.environ.get("RIDE_CONTACT_EMAIL", "")

_BODY = """
<h1>Rohv and your data</h1>
<p class="lede">Rohv turns the rides your devices record into one ride each, with what it says about you and what to do
next. Rohv is made by Kova Labs in Toronto. This page says what Rohv keeps, why, and who sees it. Updated {updated}.</p>

<h2>What Rohv keeps</h2>
<ul>
<li><b>Your sign-in.</b> Sign in with Apple gives Rohv an ID that only works for Rohv. Rohv doesn't ask Apple for your
email address.</li>
<li><b>What you type or pick:</b> your name on your rider card, your avatar, a goal, where your rides start (so it can be
kept off anything you share).</li>
<li><b>Rides, from the sources you connect, and nothing else from them.</b>
<ul>
<li>Apple Health: cycling workouts with their route, heart rate, calories and distance; power, cadence and speed from a
sensor paired with your Apple Watch during a ride; heart rate in the 3 minutes after each ride; and VO2 max, heart-rate
variability, resting heart rate and Cardio Recovery. Never sleep, other workouts, or anything else in Health.</li>
<li>A Garmin file you add: the cycling rides in it (route, heart rate, power, climbing). Other activities are skipped.</li>
</ul></li>
<li>The original file of every ride, so it can be read again when Rohv gets better at reading it.</li>
</ul>

<h2>Who sees it</h2>
<ul>
<li><b>You.</b> Your rides, numbers and recovery are shown only to you.</li>
<li>A ride card is shared only when you share it. Shared cards leave the route out around your home.</li>
<li>Your recovery numbers (heart-rate variability, resting heart rate, VO2 max, Cardio Recovery) are never on anything
shared.</li>
<li><b>The AI coach</b> is off unless you turn it on. When it's on, a summary of your riding, plan and goal goes to
Anthropic (the maker of Claude) to write the coach's words, under Anthropic's commercial terms, which don't let them
train their models on it.</li>
<li>Rohv is never sold, shows no ads, and has no trackers. Strava data is never used.</li>
</ul>

<h2>Where it's kept</h2>
<p>On Rohv's server in Toronto (Fly.io), over encrypted connections. Keys you give Rohv for other services are stored
encrypted.</p>

<h2>Removing it</h2>
<ul>
<li>Disconnect a source and everything it delivered is deleted.</li>
<li>Settings › Delete account deletes everything: rides, files, recovery data, goals, plans and the coach's notes. It
can't be undone.</li>
</ul>
{contact}
"""

_STYLE = """body{margin:0;background:#F3EEEE;color:#1B1618;font:17px/1.55 -apple-system,'IBM Plex Sans',system-ui,sans-serif}
main{max-width:680px;margin:0 auto;padding:40px 16px 64px}
h1{font:400 40px/1.05 'Instrument Serif',Georgia,serif;margin:0 0 12px}
h2{font:400 26px/1.1 'Instrument Serif',Georgia,serif;margin:32px 0 8px}
.lede{color:#3D3538}ul{padding-left:20px}li{margin:6px 0}a{color:#1D3A8C}
@media (prefers-color-scheme:dark){body{background:#141113;color:#FBF8F8}.lede{color:#E2DADC}a{color:#C9D3F2}}"""


def page(contact: str = CONTACT) -> str:
    who = (f'<h2>Questions</h2><p>Write to <a href="mailto:{html.escape(contact)}">{html.escape(contact)}</a>.</p>'
           if contact else "")
    return (f'<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" '
            f'content="width=device-width,initial-scale=1"><title>Rohv privacy</title><style>{_STYLE}</style>'
            f'</head><body><main>{_BODY.format(updated=UPDATED, contact=who)}</main></body></html>')


PAGE = page()
