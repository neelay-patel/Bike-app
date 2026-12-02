"""Kova Labs' website (1 Dec 2026): the company, Rohv, terms and support, served by the same server as the API so
there's one thing to run. The privacy page is backend/privacy.py, in the same layout. Plain words, like the app.
Meant for kovalabs.ca (pointed at this server with `fly certs add kovalabs.ca`); also answers on the Fly address.
The contact address comes from RIDE_CONTACT_EMAIL (a Fly secret), so it isn't in the repo."""
from __future__ import annotations

import html
import os

UPDATED = "1 December 2026"
FONT_DIR = os.path.join(os.path.dirname(__file__), "site_fonts")
FONT_FILES = {"IBMPlexSans-Regular.ttf", "IBMPlexSans-SemiBold.ttf", "InstrumentSerif-Regular.ttf",
              "IBMPlexMono-Regular.ttf", "OFL-IBMPlexSans.txt", "OFL-InstrumentSerif.txt", "OFL-IBMPlexMono.txt"}


def contact() -> str:
    return os.environ.get("RIDE_CONTACT_EMAIL", "")


def mail_link() -> str:
    c = contact()
    return f'<a href="mailto:{html.escape(c)}">{html.escape(c)}</a>' if c else "the address on our support page"


# --- the mark: the same road as the app icon (scripts/make_icon.swift, RohvMark in Rohv.swift) -----------------
def _legs():
    widths = [112, 90, 72, 56]

    def turn(i):
        y = 880 - 120 * i
        x0 = 170 if i % 2 == 0 else 860
        return x0 + (512 - x0) * (880 - y) / 680, y
    out = []
    for i in range(4):
        ax, ay = turn(i)
        if i:
            ay -= (widths[i - 1] - widths[i]) / 2   # raised so the tops meet
        out.append(((ax, ay), turn(i + 1), widths[i]))
    return out


def mark_svg(px: int, tile: bool = True) -> str:
    road = "".join(f'<line x1="{a[0]:.1f}" y1="{a[1]:.1f}" x2="{b[0]:.1f}" y2="{b[1]:.1f}" stroke="#FBF8F8" '
                   f'stroke-width="{w}" stroke-linecap="round"/>' for a, b, w in _legs())
    ground = '<rect width="1024" height="1024" rx="230" fill="#141113"/>' if tile else ""
    return (f'<svg width="{px}" height="{px}" viewBox="0 0 1024 1024" role="img" aria-label="Rohv">{ground}{road}'
            f'<circle cx="512" cy="262" r="66" fill="#F2C230"/></svg>')


# --- layout ----------------------------------------------------------------------------------------------------
STYLE = """@font-face{font-family:'IBM Plex Sans';font-weight:400;src:url(/fonts/IBMPlexSans-Regular.ttf)}
@font-face{font-family:'IBM Plex Sans';font-weight:600;src:url(/fonts/IBMPlexSans-SemiBold.ttf)}
@font-face{font-family:'Instrument Serif';font-weight:400;src:url(/fonts/InstrumentSerif-Regular.ttf)}
@font-face{font-family:'IBM Plex Mono';font-weight:400;src:url(/fonts/IBMPlexMono-Regular.ttf)}
:root{--ground:#F3EEEE;--surface:#FBF8F8;--line:#E6DEDF;--ink:#1B1618;--soft:#3D3538;--muted:#5E5559;--label:#6E6468;
--cobalt:#1D3A8C;--panel:#141113;--yellow:#F2C230}
@media (prefers-color-scheme:dark){:root{--ground:#141113;--surface:#1E1A1C;--line:#3A3336;--ink:#FBF8F8;--soft:#E2DADC;
--muted:#BDB4B7;--label:#BDB4B7;--cobalt:#C9D3F2}}
*{box-sizing:border-box}
body{margin:0;background:var(--ground);color:var(--ink);font:17px/1.55 'IBM Plex Sans',-apple-system,system-ui,sans-serif}
a{color:var(--cobalt)}
.wrap{max-width:760px;margin:0 auto;padding:0 20px}
header{display:flex;align-items:center;justify-content:space-between;gap:16px;padding:22px 0;flex-wrap:wrap}
.brand{color:var(--ink);text-decoration:none;font-weight:600;font-size:19px;letter-spacing:-.02em}
nav{display:flex;gap:18px;flex-wrap:wrap}nav a{color:var(--soft);text-decoration:none;font-size:15px}
nav a:hover{color:var(--ink)}
.lab{font:400 11px/1.4 'IBM Plex Mono',monospace;letter-spacing:.16em;text-transform:uppercase;color:var(--label)}
h1{font:400 44px/1.05 'Instrument Serif',Georgia,serif;margin:8px 0 12px}
h2{font:400 28px/1.1 'Instrument Serif',Georgia,serif;margin:40px 0 10px}
h3{font-size:17px;margin:0 0 4px}
p,li{color:var(--soft)}ul{padding-left:20px}li{margin:6px 0}
.lede{font-size:19px;color:var(--soft)}
.hero{background:var(--panel);color:#FBF8F8;border-radius:28px;padding:44px 24px 40px;margin:8px 0 12px;text-align:center}
.word{font:600 64px/1 'IBM Plex Sans',sans-serif;letter-spacing:-.035em;margin:22px 0 14px;color:#FBF8F8}
.hero p{color:#E2DADC;max-width:460px;margin:0 auto;font-size:18px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px;margin-top:14px}
.card{background:var(--surface);border:1px solid var(--line);border-radius:20px;padding:18px}
.card p{margin:0;font-size:15px}
footer{margin:56px 0 40px;padding-top:18px;border-top:1px solid var(--line);font-size:14px;color:var(--muted);
display:flex;gap:16px;flex-wrap:wrap}footer a{color:var(--muted)}"""


def page(title: str, body: str, description: str = "") -> str:
    nav = '<nav><a href="/#rohv">Rohv</a><a href="/privacy">Privacy</a><a href="/terms">Terms</a><a href="/support">Support</a></nav>'
    meta = f'<meta name="description" content="{html.escape(description)}">' if description else ""
    return (f'<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" '
            f'content="width=device-width,initial-scale=1"><title>{html.escape(title)}</title>{meta}'
            f'<style>{STYLE}</style></head><body><div class="wrap">'
            f'<header><a class="brand" href="/">Kova Labs</a>{nav}</header>'
            f'<main>{body}</main>'
            f'<footer><span>© 2026 Kova Labs, Toronto, Canada</span><a href="/privacy">Privacy</a><a href="/terms">Terms</a>'
            f'<a href="/support">Support</a></footer></div></body></html>')


# --- pages -----------------------------------------------------------------------------------------------------
def home() -> str:
    body = f"""
<section class="hero" id="rohv">
{mark_svg(112)}
<div class="word">rohv</div>
<p>Every device you ride with, in one ride. What it says about you, and what to do next.</p>
</section>
<p class="lab" style="text-align:center">An iPhone app for cyclists · in testing with a small group of riders</p>

<h2>What Rohv does</h2>
<div class="grid">
<div class="card"><h3>One ride from every device</h3><p>Your bike computer's route and climbing, your watch's heart rate
and calories, your trainer's power: joined into one ride, field by field, and every number says where it came from.</p></div>
<div class="card"><h3>A ride card worth keeping</h3><p>Each ride's story, led by what it says about you: a climb you got
faster on, a longest ride, a week that adds up.</p></div>
<div class="card"><h3>A coach that follows your riding</h3><p>A week of jobs any fitting ride can do, re-planned after every
ride, with the reason behind each one. Ride further, ride faster.</p></div>
</div>

<h2>Works with</h2>
<ul>
<li><b>Apple Watch and Apple Health:</b> your cycling workouts, their route and heart rate, and power from a trainer paired
with your Watch.</li>
<li><b>Garmin:</b> your rides from an Edge or a Garmin watch. Today through the history file Garmin lets you download;
signing in with Garmin, so new rides arrive by themselves, is coming.</li>
<li><b>Zwift:</b> through Garmin Connect, with your trainer's power and the climbing Zwift reports.</li>
</ul>
<p>Rohv reads only what a ride needs, keeps your data to you, and never sells it. <a href="/privacy">How Rohv handles your
data</a>.</p>

<h2>Kova Labs</h2>
<p>Kova Labs is a small, independent studio in Toronto, Canada. Rohv is our first app, made by a rider for riders who want
to get better. Questions or ideas: {mail_link()}.</p>
"""
    return page("Kova Labs · Rohv, every device you ride with in one ride", body,
                "Kova Labs makes Rohv, an iPhone app that joins every device you ride with into one ride, and coaches from it.")


def terms() -> str:
    body = f"""
<p class="lab">Rohv · terms of use</p>
<h1>Using Rohv</h1>
<p class="lede">The deal, in plain words. Updated {UPDATED}.</p>

<h2>Who we are</h2>
<p>Rohv is made by Kova Labs, Toronto, Ontario, Canada. Contact: {mail_link()}.</p>

<h2>Rohv is in testing</h2>
<p>Rohv is free while it's being tested. Things will change, some will break, and it may be unavailable at times. Tell us
when something's wrong and we'll fix it.</p>

<h2>Your account</h2>
<ul>
<li>You sign in with Apple. One account per person, and keep your phone locked.</li>
<li>If you're under 18, use Rohv with a parent's or guardian's OK.</li>
<li>You can delete your account any time in Rohv's Settings; it deletes everything Rohv keeps about you.</li>
</ul>

<h2>Your data</h2>
<p>Your rides are yours. Rohv uses them only to show you your riding, coach you and make your cards, as the
<a href="/privacy">privacy page</a> describes. We never sell them.</p>

<h2>Riding and training</h2>
<ul>
<li>Rohv's numbers, plans, routes and the coach's words are general guidance, not medical advice. Talk to a doctor before
you start hard training or if anything feels wrong, and stop if you feel unwell.</li>
<li>Ride within your limits and follow the rules of the road. Check any route yourself before you ride it: Rohv can't know
every road's conditions or whether it's legal or safe to ride today.</li>
<li>Numbers come from your devices and can be wrong. Rohv says where each one came from, so you can judge.</li>
</ul>

<h2>Fair use</h2>
<p>Don't use Rohv to harm anyone, to reach another rider's data, or to overload or break the service. Don't copy the app
or resell its data.</p>

<h2>Other services</h2>
<p>Apple Health, Garmin, Zwift and the other services you connect have their own terms. Rohv reads from them only what
you allow, and disconnecting one deletes what it gave Rohv.</p>

<h2>No promises beyond these</h2>
<p>Rohv is provided as it is. As far as the law allows, Kova Labs isn't responsible for losses that come from using it,
from it being unavailable, or from numbers that turn out wrong.</p>

<h2>Changes</h2>
<p>We may change these terms or Rohv itself; when the change matters, we'll say so in the app first. We may also end the
service, with notice, and you can always delete your account. These terms are governed by the laws of Ontario and Canada.</p>
"""
    return page("Rohv terms of use", body, "The terms for using Rohv, in plain words.")


def support() -> str:
    body = f"""
<p class="lab">Rohv · support</p>
<h1>Help with Rohv</h1>
<p class="lede">Write to {mail_link()} and you'll hear back from the person who makes it, usually within a couple of days.</p>

<h2>My rides aren't arriving</h2>
<ul>
<li><b>Apple Watch:</b> in the Health app, check that Rohv may read workouts, heart rate and routes (Health › your
picture › Apps › Rohv), and keep Background App Refresh on for Rohv. Opening Rohv also checks for new rides.</li>
<li><b>Garmin:</b> until signing in with Garmin is ready, ask Garmin for your data (Garmin account › Data Management ›
Export Your Data), then add the file in Rohv. Adding it again later only adds the new rides.</li>
<li><b>Zwift:</b> connect Zwift to Garmin in Zwift's settings; your trainer rides then reach Rohv through Garmin.</li>
</ul>

<h2>Disconnecting a source</h2>
<p>In Rohv, open You and tap the gear: your sources are at the top of Settings. Disconnecting one deletes everything it gave Rohv.</p>

<h2>Deleting your account</h2>
<p>Settings › Your account › Delete my account. Your rides, their files, recovery data, goals, plans and the coach's notes
are deleted from Rohv's server; nothing is deleted from Apple Health or Garmin. It can't be undone.</p>

<h2>Signing in</h2>
<p>Rohv uses Sign in with Apple. If you sign in on a new phone with the same Apple ID, your rides are there.</p>

<p style="margin-top:28px">More: <a href="/privacy">what Rohv keeps and who sees it</a> · <a href="/terms">terms of use</a>.</p>
"""
    return page("Rohv support", body, "Help with Rohv: rides not arriving, sources, signing in, deleting your account.")
