"""Rohv's privacy policy (GET /privacy), in plain words, in the site's layout (backend/site.py). Keep it true to
CLAUDE.md's rules on what is read from each source; change both together. Garmin's developer programme asks that it
says what Garmin data is read, why, who else handles it, and how it's deleted."""
from .site import mail_link, page as site_page

UPDATED = "2 December 2026"

_BODY = """
<p class="lab">Rohv · privacy</p>
<h1>Rohv and your data</h1>
<p class="lede">Rohv turns the rides your devices record into one ride each, with what it says about you and what to do
next. Rohv is made by Kova Labs in Toronto, Canada. This page says what Rohv keeps, why, who sees it, and how to remove
it. Updated {updated}.</p>

<h2>What Rohv keeps</h2>
<ul>
<li><b>Your sign-in.</b> Sign in with Apple gives Rohv an ID that only works for Rohv. Rohv doesn't ask Apple for your
email address.</li>
<li><b>What you type or pick:</b> your name on your rider card, your avatar, a goal, where your rides start (so it can be
kept off anything you share).</li>
<li><b>Rides, from the sources you connect, and nothing else from them.</b>
<ul>
<li><b>Apple Health:</b> cycling workouts with their route, heart rate, calories and distance; power, cadence and speed
from a sensor paired with your Apple Watch during a ride; heart rate in the 3 minutes after each ride; and VO2 max,
heart-rate variability, resting heart rate and Cardio Recovery. Never sleep, other workouts, or anything else in
Health.</li>
<li><b>Garmin Connect</b>, when you sign in with Garmin: your cycling activities (including indoor and virtual rides),
each as the original activity file Garmin provides: route, time, distance, heart rate, power, cadence, climbing and
calories. Rohv doesn't request your other activities, sleep, stress, steps or any other Garmin data.</li>
<li><b>A Garmin export file you add:</b> the cycling rides in it. Other activities are skipped.</li>
</ul></li>
<li>The original file of every ride, so it can be read again when Rohv gets better at reading it.</li>
</ul>

<h2>What it's used for</h2>
<p>Only to show you your own riding: merging each ride from your devices, your ride cards, tallies and bests, your
training plan and the coach's words. Your data is never sold, never shared for anyone else's use, never used for ads,
and never used to train, evaluate or improve AI models.</p>

<h2>AI transparency</h2>
<ul>
<li>Rohv's numbers (your totals, bests, training load and plan) are worked out by Rohv's own code, not by AI.</li>
<li>Rohv has an optional AI coach, written by Anthropic's Claude, that puts your riding into words and answers your
questions. <b>It is off unless you turn it on.</b> Rohv first shows you what it receives, and it's on only once you
agree; Rohv records when you agreed and to which words.</li>
<li>When it's on, it receives a summary of your riding (including rides from Garmin and Apple Health), plan, goal and
recovery: numbers and dates, never your GPS tracks, where you ride or your original files.</li>
<li><b>You can withdraw at any time</b> in the app (Settings › Your coach). It's off at once, nothing more is sent,
and Rohv keeps working without it. You can also write to us ({contact}).</li>
<li>Nothing from your data, including Garmin data, is used to train, evaluate or improve any AI model, by us or by
Anthropic.</li>
</ul>

<h2>Who sees it</h2>
<ul>
<li><b>You.</b> Your rides, numbers and recovery are shown only to you.</li>
<li>A ride card is shared only when you share it. Shared cards leave the route out around your home.</li>
<li>Your recovery numbers (heart-rate variability, resting heart rate, VO2 max, Cardio Recovery) are never on anything
shared.</li>
<li><b>Garmin data</b> is shown only to you and is never passed to anyone else, apart from the services below that run
Rohv for us.</li>
<li>Rohv is never sold, shows no ads, and has no trackers or analytics. Strava data is never used.</li>
</ul>

<h2>Services that handle data for Rohv</h2>
<ul>
<li><b>Fly.io</b> runs Rohv's server and stores its data, in Toronto, Canada.</li>
<li><b>Anthropic</b> (the maker of Claude) writes the AI coach's words, only if you turn the coach on. It then receives a
summary of your riding, plan, goal and recovery, under Anthropic's commercial terms, which don't let them train their
models on it or keep it beyond what they need to answer.</li>
<li><b>Apple</b> provides Sign in with Apple and Apple Health, under Apple's own privacy policy.</li>
</ul>

<h2>Where it's kept</h2>
<p>On Rohv's server in Toronto, over encrypted connections. Keys and sign-in tokens for other services, such as Garmin,
are stored encrypted, and Rohv never sees your Garmin password.</p>

<h2>Your choices: see, correct, export, remove</h2>
<ul>
<li><b>See it:</b> everything Rohv keeps about you is shown to you in the app.</li>
<li><b>Correct it:</b> change your name, avatar or goal in the app; delete a ride that's wrong; or ask us to
fix anything else.</li>
<li><b>Export it:</b> ask ({contact}) and we'll send you a copy of your data, including the original ride files, within
30 days.</li>
<li><b>Withdraw consent:</b> disconnect any source, turn the AI coach off, or delete your account, as below.</li>
<li><b>Disconnect a source</b> (You › Settings) and everything it delivered is deleted. Disconnecting Garmin also removes
Rohv's access to your Garmin account; you can remove it from Garmin Connect's settings too.</li>
<li><b>Delete account.</b> Settings › Your account › Delete my account deletes everything: rides, files, recovery data,
goals, plans and the coach's notes. It can't be undone.</li>
<li>Nothing is deleted from Apple Health or Garmin Connect themselves.</li>
</ul>

<h2>Children</h2>
<p>Rohv isn't meant for children under 13.</p>

<h2>Changes and questions</h2>
<p>If this page changes in a way that matters, Rohv will say so in the app first. Questions, or a request for a copy of
your data: {contact}.</p>
"""


def page() -> str:
    return site_page("Rohv privacy", _BODY.format(updated=UPDATED, contact=mail_link()),
                     "What Rohv keeps, why, who sees it, and how to remove it.")
