"""The AI coach (docs/train-tab.md, step 5): words on top of the engine.

The engine calculates; the AI only writes. For each ride the backend builds a facts packet (what kind of training
it was, what it counted as, the numbers, new bests, the goal and its numbers, the last two weeks of riding, how it
felt, what's next). Claude writes a headline and a short story in the fixed format of docs/train-words.md. Then:

- the **number check**: every number in the reply must appear in the facts packet, or the reply is thrown away and
  the engine's own words stay;
- results are **saved by the hash of their inputs** and only redone when the facts change;
- each call's tokens and cost go in a **cost log**;
- the **policy gate**: only riders with the personal-use setting on (`python -m backend ai --user N on`) ever have
  data sent to an AI service. The packet never holds GPS, place names, or recovery data (HRV, resting heart rate);
- the rule-based words are always the fallback: no key, the setting off, a slow or failed call, a refusal, a
  rejected reply.

The key is read from ANTHROPIC_API_KEY or ~/.config/kova/anthropic_api_key (never in the repo or the logs).
"""
from __future__ import annotations

import hashlib
import json
import logging
import os
import re
import threading
import time
from typing import Optional

log = logging.getLogger("uvicorn.error")

MODEL = "claude-sonnet-5-5"   # Claude Sonnet 5.5 since 24 Nov 2026 (was Opus 5.5): half the price, Neelay's call on cost
PRICE_PER_MTOK = {"input": 2.00, "output": 10.00, "cache_read": 0.10, "cache_write": 2.50}   # Claude Sonnet 5.5

# Every rider's coach, all of it (ride words, briefs, reviews, chat), per calendar month in their time zone (2 Dec
# 2026). Neelay's own coach cost about $1 in November; at the cap the coach goes quiet until the 1st and the engine's
# words stay.
MONTH_LIMIT_USD = 5.00

# The coach is opt-in (2 Dec 2026): off until the rider agrees to this, which is shown to them as it is here and
# recorded with its id. Garmin's developer programme asks for explicit consent before AI processes Garmin data, with
# an easy way to withdraw it; the privacy page (backend/privacy.py, "AI transparency") says the same. Change the id
# whenever the words change what the rider agrees to.
CONSENT = {
    "wording": "coach-2026-12-02b",   # a new id whenever these words change: a rider agrees to the words they read
    "title": "Meet your coach",
    "lede": "Want to get faster, go further, or just keep up with the group? Your coach reads every ride, explains "
            "what it means, plans your week towards your goal, and answers anything you ask.",
    "lines": [
        "Powered by Claude, from Anthropic.",
        "It sees the numbers from your rides (Garmin and Apple Health too), your plan, goal and recovery. "
        "Never your maps or where you ride.",
        "Your data never trains any AI.",
    ],
    "withdraw": "Off any time in Settings.",
    "yes": "Turn on my coach",
    "no": "Maybe later",
}
KEY_FILE = os.path.expanduser(os.environ.get("KOVA_ANTHROPIC_KEY_FILE", "~/.config/kova/anthropic_api_key"))
PROMPT_VERSION = 3           # bump when the instructions change, so saved stories are written again

SYSTEM = """You are the coach in Rohv, a cycling app. You write the short words on a rider's ride note. The app's
engine has already worked everything out; you turn its facts into words the rider reads right the first time.

Write two things:
- headline: at most 7 words. What this ride was, for this rider. Specific, never hype.
- story: one to three short sentences, about 40 words in all, for the card labelled WHAT IT MEANS: the link
  between this ride and the rider's goal, said honestly (moved, held or dropped). Praise only what's earned, and name it. If something isn't
  moving yet, say when we'll be able to tell, only if the facts say so.

Rules (Rohv's words guide):
- Use only numbers that appear in the facts, written the same way. Never calculate new numbers (no differences,
  percentages, totals or averages of your own). It is fine to use no numbers at all.
- Plain words. Never: FTP, TSS, CTL, zones by number, ERG, "load", "compliance", "matched". Say "what you could hold
  for about an hour", "your best hard minute", "easy", "hard".
- Never empty praise ("Great job!", "Crushed it", "Beast mode"). Never guilt about missed sessions.
- Speak to the rider as "you". Use "I" only for a decision the coach made.
- Indoors or out is the rider's choice: never suggest one is better.
- Don't give medical advice. Don't mention recovery numbers.
- If the rider said how the ride felt, take it into account; when the facts say what changed because of it (the
  targets going up after a hard session felt easy), say so in a few words.
- Praise only what the facts' done_well names, in your own words (its numbers as written); if done_well is empty,
  praise nothing. Never a comparison that shames.
- Don't repeat the "one thing to try" or "what's next": the card shows those separately. But stay consistent
  with the one thing to try: never praise what it asks the rider to change (an easy day ridden hard is not "good
  steady work").
"""

SCHEMA = {
    "type": "object",
    "properties": {
        "headline": {"type": "string", "description": "At most 7 words."},
        "story": {"type": "string", "description": "One to three short sentences for WHAT IT MEANS."},
    },
    "required": ["headline", "story"],
    "additionalProperties": False,
}

REVIEW_SYSTEM = """You are the coach in Rohv, a cycling app. You write the Sunday review of a rider's week. The app's
engine has already worked everything out: how the week went, and the changes it proposes for next week, each made by
a fixed rule and checked against the plan's limits. You put it into words the rider reads right the first time.

Write two things:
- summary: two to four short sentences, about 60 words: how the week went, honestly, and what it means for the goal.
  Praise only what's earned, and name it; never guilt about what was missed or let go.
- proposals: for each proposed change in the facts, its id and one sentence on why it helps, in plain words. Keep
  every proposal: you may not add a change, drop one, or change what it does.

Rules (Rohv's words guide):
- Use only numbers that appear in the facts, written the same way. Never calculate new numbers.
- Plain words. Never: FTP, TSS, CTL, zones by number, ERG, "load", "compliance". Say "what you could hold for about
  an hour", "your best hard minute", "easy", "hard".
- Never empty praise ("Great job!", "Crushed it"). Speak to the rider as "you"; "I" only for a decision the coach
  made. Indoors or out is the rider's choice. No medical advice; never mention recovery numbers.
"""

REVIEW_SCHEMA = {
    "type": "object",
    "properties": {
        "summary": {"type": "string", "description": "Two to four short sentences."},
        "proposals": {"type": "array", "items": {
            "type": "object",
            "properties": {"id": {"type": "string"}, "why": {"type": "string"}},
            "required": ["id", "why"], "additionalProperties": False}},
    },
    "required": ["summary", "proposals"],
    "additionalProperties": False,
}

BRIEF_SYSTEM = """You are the coach in Rohv, a cycling app. You write the rider's morning brief: a notification
early in the morning and the first words on the Train tab. The app's engine has already decided today (a session or rest), why,
and what's next; you turn its facts into words the rider reads in a glance and wants to act on.

Write two things:
- title: at most 6 words. Today, plainly: the session's name and its heart ("Sweet spot: 2 × 11 min"), or
  "Rest day". No hype.
- body: one or two short sentences, at most 30 words: what to do and why it matters for the goal, like a good coach
  would say it over coffee. If there's a ride from yesterday or the day before with something done well, you may
  nod to it in a few words. On a rest day, say why rest helps.

Rules (Rohv's words guide):
- Use only numbers that appear in the facts, written the same way. Never calculate new numbers.
- Plain words. Never: FTP, TSS, CTL, zones by number, ERG, "load", "compliance". Never empty praise ("Great job!").
- Speak to the rider as "you". Indoors or out is the rider's choice: never suggest one. No medical advice.
- Don't change the plan: today's session or rest is the engine's.
"""

BRIEF_SCHEMA = {
    "type": "object",
    "properties": {"title": {"type": "string", "description": "At most 6 words."},
                   "body": {"type": "string", "description": "One or two short sentences."}},
    "required": ["title", "body"],
    "additionalProperties": False,
}

PLAN_VERSION = 3             # bump when the planning instructions change, so weeks are planned again


def _plan_system() -> str:
    from rideengine.analysis import coachplan
    return """You are the coach in Rohv, a cycling app, and you plan the rider's week. The rider wants to get
faster and go further, towards their goal, and to feel the training build week to week. The app's engine measures
everything (what each ride did, how hard, how it felt) and referees your plan against hard limits; you decide.

You get this week's open sessions as the app's simple rules would size them, the rides of the last six weeks with
what each did and how it felt, what was ridden against the targets, the most of each job's work ridden lately, the
week's limits, recovery's one word, the goal and how far away it is.

Plan this week's open sessions: for each one you change, choose a workout from the library, its level and its
minutes, and say why in one short sentence the rider will read on the session ("why"; never say which day: the
app places the sessions on the days left). Leave a session out to keep it as the rules have it. Set aim_watts: what the rider could hold for about an hour, which every target is a share
of. Write week_note: one or two sentences on what this week builds and why.

How to coach (in this order: growth first, then earned encouragement, then teaching why):
- Progress one thing at a time and keep it earned: done in full and felt good or easy, step it up (more reps, then
  longer, then harder); felt hard but done, hold; partly done, hold or ease; wrecked or something hurt, step back.
- aim_watts is what every target is worked out from. The estimate from the best 20 minutes is often low for a
  rider who rarely rides 20 minutes flat out, so go by how the sessions were ridden (against_targets): sets above
  their targets and felt good or easy, raise it (to the top of the limit if well above); inside them and felt good,
  a small rise; under them or felt hard, hold; wrecked or hurt, lower it.
- Some levels give the same main set; choose the level by the set it gives, not the number.
- The long ride grows too, about 10 to 15 minutes a week when the last one went well, towards what the goal needs.
- Variety within a job keeps it fresh: alternate workouts that do the same job (surges, 30/15s, sprints for punch;
  sweet spot, threshold, over-unders for hold) rather than the same session every week.
- Recovery "strained", or the last ride wrecked or hurt: no step up anywhere this week; ease if in doubt.
- Easy days stay easy. Keep the week's mix of jobs unless the goal clearly needs otherwise. A group ride stays a
  group ride (riding with others is the point), but its minutes may grow: with no long ride in the week, it is
  the long ride.
- Stay inside every limit in the facts. A plan that breaks one comes back to you.

Words (Rohv's words guide): plain words, "you" for the rider. Use only numbers that appear in the facts or the
library. Never: FTP, TSS, CTL, zones by number, ERG, "load", "compliance". No empty praise, no guilt, no medical
advice, never mention recovery numbers. Indoors or out is the rider's choice.

The library (kind, its job, and the main set at each level for an hour's session):
""" + json.dumps(coachplan.library(), ensure_ascii=False)


def plan_schema() -> dict:
    from rideengine.analysis import coachplan
    return {
        "type": "object",
        "properties": {
            "sessions": {"type": "array", "items": {
                "type": "object",
                "properties": {"id": {"type": "string"},
                               "kind": {"type": "string", "enum": coachplan.KINDS},
                               "level": {"type": "number", "description": "One of 0, 0.25, 0.5, 0.75, 1."},
                               "minutes": {"type": "integer"},
                               "why": {"type": "string", "description": "One short sentence for the rider."}},
                "required": ["id", "kind", "level", "minutes", "why"], "additionalProperties": False}},
            "aim_watts": {"type": "integer", "description": "0 when the facts have no watts."},
            "week_note": {"type": "string"},
        },
        "required": ["sessions", "aim_watts", "week_note"],
        "additionalProperties": False,
    }


_NUM = re.compile(r"(?<![\w.])(\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?)(?![\w])")


def api_key() -> Optional[str]:
    key = os.environ.get("ANTHROPIC_API_KEY")
    if key:
        return key.strip()
    try:
        with open(KEY_FILE) as f:
            return f.read().strip() or None
    except OSError:
        return None


def numbers_in(value) -> set[str]:
    """Every number in a facts packet, in the forms a reply might write it ("1,139", "1139", "25.8", "26")."""
    out: set[str] = set()

    def add(x):
        if isinstance(x, bool) or x is None:
            return
        if isinstance(x, (int, float)):
            f = float(x)
            for v in {f, round(f), round(f, 1)}:
                s = f"{v:g}" if isinstance(v, float) else str(v)
                out.add(s)
                out.add(s.replace(".0", ""))
                if abs(v) >= 1000:
                    out.add(f"{int(round(v)):,}")
            return
        if isinstance(x, str):
            for m in _NUM.finditer(x):
                out.add(m.group(1))
                out.add(m.group(1).replace(",", ""))
            return
        if isinstance(x, dict):
            for v in x.values():
                add(v)
        elif isinstance(x, (list, tuple)):
            for v in x:
                add(v)

    add(value)
    return out


def check_numbers(text: str, facts: dict) -> list[str]:
    """Numbers in `text` that aren't in the facts packet (an empty list means it passes)."""
    allowed = numbers_in(facts)
    bad = []
    for m in _NUM.finditer(text):
        n = m.group(1)
        if n not in allowed and n.replace(",", "") not in allowed:
            bad.append(n)
    return bad


class Coach:
    """The AI layer: one per backend. `db` is the backend's sqlite connection, `lock` its lock."""

    def __init__(self, db, lock, client=None):
        self.db = db
        self.lock = lock
        self._client = client          # tests pass a fake
        self._pending: set[str] = set()
        self._plock = threading.Lock()

    # --- the policy gate ------------------------------------------------------------------------------
    def allowed(self, user_id: int) -> bool:
        with self.lock:
            row = self.db.execute("SELECT ai_personal FROM users WHERE id = ?", (user_id,)).fetchone()
        return bool(row and row["ai_personal"]) and (self._client is not None or api_key() is not None)

    def set_allowed(self, user_id: int, on: bool) -> None:
        with self.lock:
            self.db.execute("UPDATE users SET ai_personal = ? WHERE id = ?", (1 if on else 0, user_id))

    # --- the rider's consent (opt-in, 2 Dec 2026) ---------------------------------------------------------
    def available(self) -> bool:
        """Whether this server can run the coach at all (it has an API key)."""
        return self._client is not None or api_key() is not None

    def consent(self, user_id: int) -> dict:
        """Whether the coach is on for this rider, since when and to which words, and the words to ask with."""
        with self.lock:
            row = self.db.execute("SELECT ai_personal, ai_consent_at, ai_consent_wording, ai_off_at FROM users "
                                  "WHERE id = ?", (user_id,)).fetchone()
        return {"on": bool(row and row["ai_personal"]), "available": self.available(),
                "since": row["ai_consent_at"] if row else None, "wording": row["ai_consent_wording"] if row else None,
                "off_at": row["ai_off_at"] if row else None, "ask": CONSENT}

    def set_consent(self, user_id: int, on: bool, wording: Optional[str] = None) -> dict:
        """The rider turns the coach on (agreeing to CONSENT, whose id they send back) or off. Off takes effect at
        once: allowed() is checked before every call, so nothing more is sent."""
        if on:
            if wording != CONSENT["wording"]:
                raise ValueError("Those words have changed. Open the coach again to read what it receives.")
            if not self.available():
                raise ValueError("The coach isn't available on this server yet.")
            with self.lock:
                self.db.execute("UPDATE users SET ai_personal = 1, ai_consent_at = ?, ai_consent_wording = ?, "
                                "ai_off_at = NULL WHERE id = ?", (time.time(), wording, user_id))
        else:
            with self.lock:
                self.db.execute("UPDATE users SET ai_personal = 0, ai_off_at = ? WHERE id = ?", (time.time(), user_id))
        return self.consent(user_id)

    # --- the monthly cap ------------------------------------------------------------------------------------
    def month_start(self, user_id: int, now: Optional[float] = None) -> "datetime":
        from datetime import datetime
        from zoneinfo import ZoneInfo
        with self.lock:
            row = self.db.execute("SELECT tz FROM users WHERE id = ?", (user_id,)).fetchone()
        try:
            tz = ZoneInfo(row["tz"]) if row and row["tz"] else ZoneInfo("America/Toronto")
        except Exception:
            tz = ZoneInfo("America/Toronto")
        t = datetime.fromtimestamp(now if now is not None else time.time(), tz)
        return t.replace(day=1, hour=0, minute=0, second=0, microsecond=0)

    def month_spent(self, user_id: int, now: Optional[float] = None) -> float:
        """What this rider's coach has cost this calendar month, every kind of call."""
        start = self.month_start(user_id, now).timestamp()
        with self.lock:
            row = self.db.execute("SELECT COALESCE(SUM(cost_usd), 0) AS usd FROM coach_usage WHERE user_id = ? AND at >= ?",
                                  (user_id, start)).fetchone()
        return row["usd"]

    def within_month(self, user_id: int) -> bool:
        return self.month_spent(user_id) < MONTH_LIMIT_USD

    def client(self):
        if self._client is None:
            import anthropic
            self._client = anthropic.Anthropic(api_key=api_key(), timeout=60.0, max_retries=2)
        return self._client

    # --- the ride story --------------------------------------------------------------------------------
    def ride_story(self, user_id: int, ride_id: str, facts: dict, wait: bool = False,
                   key: Optional[str] = None) -> Optional[dict]:
        """The saved story for these facts, or None. If there is none yet, it's written in the background (or
        now, with `wait`), so the screen shows the engine's words first and the coach's on the next look."""
        if not self.allowed(user_id):
            return None
        key = key or f"ride:{ride_id}"
        h = _hash(facts)
        with self.lock:
            row = self.db.execute("SELECT input_hash, output FROM coach_texts WHERE user_id = ? AND key = ?",
                                  (user_id, key)).fetchone()
        if row and row["input_hash"] == h:
            out = json.loads(row["output"])
            return out if out.get("ok") else None
        if not self.within_month(user_id):   # the month's coaching is used: the engine's words stay until the 1st
            return None
        if wait:
            return self._write(user_id, key, h, facts)
        with self._plock:
            if (user_id, key, h) in self._pending:
                return None
            self._pending.add((user_id, key, h))
        threading.Thread(target=self._write_bg, args=(user_id, key, h, facts), daemon=True).start()
        return None

    def _write_bg(self, user_id, key, h, facts):
        try:
            self._write(user_id, key, h, facts)
        except Exception:
            log.exception("coach story failed for %s", key)
        finally:
            with self._plock:
                self._pending.discard((user_id, key, h))

    def _write(self, user_id: int, key: str, h: str, facts: dict) -> Optional[dict]:
        import anthropic
        started = time.time()
        usage, out = None, {"ok": False}
        kind = key.split(":")[0]
        review = kind == "review"
        system, schema, about = {"review": (REVIEW_SYSTEM, REVIEW_SCHEMA, "week"),
                                 "brief": (BRIEF_SYSTEM, BRIEF_SCHEMA, "day")}.get(kind, (SYSTEM, SCHEMA, "ride"))
        try:
            r = self.client().beta.messages.create(
                model=MODEL,
                max_tokens=2000,
                betas=["server-side-fallback-2026-07-01"],
                fallbacks="default",
                output_config={"effort": "low", "format": {"type": "json_schema", "schema": schema}},
                system=[{"type": "text", "text": system, "cache_control": {"type": "ephemeral"}}],
                messages=[{"role": "user", "content": f"Facts about this {about} (JSON):\n"
                                                      + json.dumps(facts, sort_keys=True)}],
            )
            usage = r.usage
            if r.stop_reason == "refusal":
                out = {"ok": False, "why": "refusal"}
            elif kind == "brief":
                data = json.loads(next((b.text for b in r.content if b.type == "text"), ""))
                bad = check_numbers(data["title"] + " " + data["body"], facts)
                out = ({"ok": True, "title": data["title"].strip(), "body": data["body"].strip(), "by": "ai",
                        "model": r.model} if not bad else {"ok": False, "why": "numbers", "bad": bad})
            elif review:
                data = json.loads(next((b.text for b in r.content if b.type == "text"), ""))
                out = _check_review(data, facts) | {"model": r.model}
            else:
                text = next((b.text for b in r.content if b.type == "text"), "")
                data = json.loads(text)
                bad = check_numbers(data["headline"] + " " + data["story"], facts)
                out = ({"ok": True, "headline": data["headline"].strip(), "story": data["story"].strip(), "by": "ai",
                        "model": r.model} if not bad else {"ok": False, "why": "numbers", "bad": bad})
        except (anthropic.APIStatusError, anthropic.APIConnectionError) as exc:
            log.warning("coach call failed for %s: %s", key, type(exc).__name__)
            out = {"ok": False, "why": type(exc).__name__}
        except (ValueError, KeyError) as exc:          # unreadable JSON: keep the engine's words
            out = {"ok": False, "why": f"reply: {type(exc).__name__}"}
        cost = _cost(usage)
        with self.lock:
            self.db.execute("INSERT OR REPLACE INTO coach_texts (user_id, key, input_hash, output, created_at) "
                            "VALUES (?, ?, ?, ?, ?)", (user_id, key, h, json.dumps(out), time.time()))
            self.db.execute("INSERT INTO coach_usage (user_id, key, model, input_tokens, output_tokens, cache_read, "
                            "cache_write, cost_usd, seconds, ok, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                            (user_id, key, MODEL, *(cost["tokens"]), cost["usd"], round(time.time() - started, 2),
                             1 if out.get("ok") else 0, time.time()))
        return out if out.get("ok") else None

    def saved(self, user_id: int, key: str) -> Optional[dict]:
        """The last good words saved under this key, whatever facts they were written for (no call)."""
        if not self.allowed(user_id):
            return None
        with self.lock:
            row = self.db.execute("SELECT output FROM coach_texts WHERE user_id = ? AND key = ?", (user_id, key)).fetchone()
        out = json.loads(row["output"]) if row else None
        return out if out and out.get("ok") else None

    def morning_brief(self, user_id: int, day: str, facts: dict) -> Optional[dict]:
        """The morning brief in the coach's words, for these facts (written in the background the first time; the
        engine's words stay until then, and whenever a reply fails its checks)."""
        return self.ride_story(user_id, day, facts, key=f"brief:{day}")

    def week_review(self, user_id: int, week_start: str, facts: dict) -> Optional[dict]:
        """The Sunday review in the coach's words, for these facts (written in the background the first time, like
        a ride story). The engine's words stay when there's none."""
        return self.ride_story(user_id, week_start, facts, key=f"review:{week_start}")

    # --- the week's plan (coach plans, engine referees: rideengine/analysis/coachplan.py; 7 Dec 2026) -------------
    def plan_week(self, user_id: int, week_start: str, facts: dict, check, on_ok, wait: bool = False) -> Optional[dict]:
        """The coach's plan for this week, if one was made for these facts; else it's made in the background (the
        rules' week shows until then). `check(plan)` returns what a plan breaks; `on_ok(plan)` stores a good one."""
        if not self.allowed(user_id):
            return None
        key = f"plan:{week_start}"
        h = _hash({"plan": PLAN_VERSION, **facts})
        with self.lock:
            row = self.db.execute("SELECT input_hash, output FROM coach_texts WHERE user_id = ? AND key = ?",
                                  (user_id, key)).fetchone()
        if row and row["input_hash"] == h:
            out = json.loads(row["output"])
            return out if out.get("ok") else None
        if not self.within_month(user_id):
            return None
        if wait:
            return self._plan(user_id, key, h, facts, check, on_ok)
        with self._plock:
            if (user_id, key, h) in self._pending:
                return None
            self._pending.add((user_id, key, h))

        def run():
            try:
                self._plan(user_id, key, h, facts, check, on_ok)
            except Exception:
                log.exception("coach plan failed for %s", key)
            finally:
                with self._plock:
                    self._pending.discard((user_id, key, h))
        threading.Thread(target=run, name=f"coach-{key}", daemon=True).start()
        return None

    PLAN_TRIES = 2                 # the first plan, and one more with what it broke

    def _plan(self, user_id: int, key: str, h: str, facts: dict, check, on_ok) -> Optional[dict]:
        import anthropic
        from rideengine.analysis import coachplan
        allowed_numbers = {"facts": facts, "library": coachplan.library()}
        messages = [{"role": "user", "content": "Facts about this week (JSON):\n" + json.dumps(facts, sort_keys=True)}]
        out = {"ok": False}
        for attempt in range(self.PLAN_TRIES):
            started, usage = time.time(), None
            try:
                r = self.client().beta.messages.create(
                    model=MODEL,
                    max_tokens=16000,
                    betas=["server-side-fallback-2026-07-01"],
                    fallbacks="default",
                    thinking={"type": "adaptive"},
                    output_config={"effort": "medium", "format": {"type": "json_schema", "schema": plan_schema()}},
                    system=[{"type": "text", "text": _plan_system(), "cache_control": {"type": "ephemeral"}}],
                    messages=messages,
                    timeout=240.0,
                )
                usage = r.usage
                if r.stop_reason == "refusal":
                    out = {"ok": False, "why": "refusal"}
                elif r.stop_reason == "max_tokens":
                    out = {"ok": False, "why": "max_tokens"}
                else:
                    text = next((b.text for b in r.content if b.type == "text"), "")
                    data = json.loads(text)
                    problems = list(check(data))
                    words = " ".join([data.get("week_note", "")] + [e.get("why", "") for e in data.get("sessions", [])])
                    bad = check_numbers(words, allowed_numbers)
                    if bad:
                        problems.append("numbers that aren't in the facts or the library: " + ", ".join(bad))
                    if not problems:
                        out = {"ok": True, "by": "ai", "model": r.model, "tries": attempt + 1,
                               **({"first_problems": out["problems"]} if out.get("problems") else {}),
                               "sessions": data.get("sessions", []), "aim_watts": data.get("aim_watts") or None,
                               "week_note": (data.get("week_note") or "").strip()}
                    else:
                        out = {"ok": False, "why": "limits", "problems": problems, "tries": attempt + 1}
                        messages += [{"role": "assistant", "content": text},
                                     {"role": "user", "content": "That plan breaks these limits:\n- "
                                      + "\n- ".join(problems) + "\nSend the whole plan again, inside every limit."}]
            except (anthropic.APIStatusError, anthropic.APIConnectionError) as exc:
                log.warning("coach plan call failed for %s: %s", key, type(exc).__name__)
                out = {"ok": False, "why": type(exc).__name__}
            except (ValueError, KeyError, TypeError) as exc:
                out = {"ok": False, "why": f"reply: {type(exc).__name__}"}
            cost = _cost(usage)
            with self.lock:
                self.db.execute("INSERT INTO coach_usage (user_id, key, model, input_tokens, output_tokens, cache_read, "
                                "cache_write, cost_usd, seconds, ok, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                                (user_id, key, MODEL, *(cost["tokens"]), cost["usd"], round(time.time() - started, 2),
                                 1 if out.get("ok") else 0, time.time()))
            if out.get("ok") or out.get("why") != "limits":
                break
        with self.lock:
            self.db.execute("INSERT OR REPLACE INTO coach_texts (user_id, key, input_hash, output, created_at) "
                            "VALUES (?, ?, ?, ?, ?)", (user_id, key, h, json.dumps(out), time.time()))
        if out.get("ok"):
            on_ok(out)
            return out
        log.info("coach plan for %s not used: %s", key, out.get("why"))
        return None

    def spend(self, user_id: int) -> dict:
        with self.lock:
            row = self.db.execute("SELECT COUNT(*) AS n, COALESCE(SUM(cost_usd), 0) AS usd, COALESCE(SUM(ok), 0) AS ok "
                                  "FROM coach_usage WHERE user_id = ?", (user_id,)).fetchone()
        return {"calls": row["n"], "ok": row["ok"], "usd": round(row["usd"], 4)}


def _check_review(data: dict, facts: dict) -> dict:
    """The review's words pass only if every number is in the facts and every proposal is there, unchanged in
    number: the AI words the engine's changes, it never adds or drops one."""
    want = [p["id"] for p in facts.get("proposals", [])]
    got = {p["id"]: p["why"].strip() for p in data.get("proposals", [])}
    if sorted(got) != sorted(want):
        return {"ok": False, "why": "proposals"}
    bad = check_numbers(data["summary"] + " " + " ".join(got.values()), facts)
    if bad:
        return {"ok": False, "why": "numbers", "bad": bad}
    return {"ok": True, "summary": data["summary"].strip(), "proposals": got, "by": "ai"}


def _hash(facts: dict) -> str:
    return hashlib.sha256((str(PROMPT_VERSION) + MODEL + json.dumps(facts, sort_keys=True)).encode()).hexdigest()


def _cost(usage) -> dict:
    if usage is None:
        return {"tokens": (0, 0, 0, 0), "usd": 0.0}
    i = getattr(usage, "input_tokens", 0) or 0
    o = getattr(usage, "output_tokens", 0) or 0
    cr = getattr(usage, "cache_read_input_tokens", 0) or 0
    cw = getattr(usage, "cache_creation_input_tokens", 0) or 0
    usd = (i * PRICE_PER_MTOK["input"] + o * PRICE_PER_MTOK["output"] + cr * PRICE_PER_MTOK["cache_read"]
           + cw * PRICE_PER_MTOK["cache_write"]) / 1e6
    return {"tokens": (i, o, cr, cw), "usd": round(usd, 6)}
