"""Database: SQLite for development. The SQL is kept plain so it moves to Postgres with little change
(JSON text columns become jsonb, BLOB becomes bytea)."""
from __future__ import annotations

import sqlite3
import time
import zlib

SCHEMA = """
CREATE TABLE IF NOT EXISTS users (
    id            INTEGER PRIMARY KEY,
    created_at    REAL NOT NULL,
    token_hash    TEXT UNIQUE,          -- dev bearer token (sha256); Sign in with Apple comes with the app
    apple_sub     TEXT UNIQUE
);
CREATE TABLE IF NOT EXISTS connections (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    provider      TEXT NOT NULL,
    secret        BLOB NOT NULL,        -- encrypted credentials (crypto.Vault)
    status        TEXT NOT NULL,        -- connected | error
    detail        TEXT,                 -- last error or sync note, shown in the app
    created_at    REAL NOT NULL,
    last_sync_at  REAL,
    PRIMARY KEY (user_id, provider)
);
CREATE TABLE IF NOT EXISTS recordings (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    provider      TEXT NOT NULL,        -- connector that delivered it
    external_id   TEXT NOT NULL,        -- the provider's id for the activity
    source        TEXT NOT NULL,        -- rideengine source key (garmin, apple_watch, ...)
    start_t       REAL NOT NULL,
    end_t         REAL NOT NULL,
    raw_path      TEXT,                 -- original file as received, kept for re-processing
    data          TEXT NOT NULL,        -- Recording as JSON, compressed (pack/unpack below)
    received_at   REAL NOT NULL,
    PRIMARY KEY (user_id, provider, external_id)
);
CREATE INDEX IF NOT EXISTS recordings_time ON recordings (user_id, start_t, end_t);
CREATE TABLE IF NOT EXISTS rides (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    ride_id       TEXT NOT NULL,        -- int(start) of the merged ride, as in the CLI store
    start_t       REAL NOT NULL,
    end_t         REAL NOT NULL,
    data          TEXT NOT NULL,        -- Ride as JSON, compressed (pack/unpack below)
    PRIMARY KEY (user_id, ride_id)
);
CREATE INDEX IF NOT EXISTS rides_time ON rides (user_id, start_t, end_t);

-- Recordings the rider deleted (with their ride): kept so a later sync or upload doesn't bring them back.
CREATE TABLE IF NOT EXISTS deleted_recordings (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    provider      TEXT NOT NULL,
    external_id   TEXT NOT NULL,
    start_t       REAL NOT NULL,
    end_t         REAL NOT NULL,
    deleted_at    REAL NOT NULL,
    PRIMARY KEY (user_id, provider, external_id)
);

-- The rider's goals (rideengine/analysis/goals.py). One active at a time; older ones kept as history.
CREATE TABLE IF NOT EXISTS goals (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    goal_id       INTEGER PRIMARY KEY AUTOINCREMENT,
    data          TEXT NOT NULL,        -- objective, aspiration, the rider's words, tags, params, ready_by
    active        INTEGER NOT NULL DEFAULT 1,
    created_at    REAL NOT NULL,
    ended_at      REAL
);
CREATE INDEX IF NOT EXISTS goals_user ON goals (user_id, active);

-- The goal's focus numbers as they stood after each ride since the goal began (10 Dec 2026: a goal number going up
-- is a moment of its own). Worked out once per ride, then kept.
CREATE TABLE IF NOT EXISTS goal_marks (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    goal_id       INTEGER NOT NULL,
    ride_id       TEXT NOT NULL,
    data          TEXT NOT NULL,        -- {marker: value}
    PRIMARY KEY (user_id, goal_id, ride_id)
);

-- The ride that first reached each of a goal's markers (4 Dec 2026: training wins, a moment of their own). ride_id
-- NULL: reached, but by no ride since the goal began. Worked out once, then kept.
CREATE TABLE IF NOT EXISTS goal_wins (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    goal_id       INTEGER NOT NULL,
    marker        TEXT NOT NULL,
    ride_id       TEXT,
    at            REAL NOT NULL,
    PRIMARY KEY (user_id, goal_id, marker)
);

-- Training plans (rideengine/analysis/plan.py): one active per rider, built from the active goal.
CREATE TABLE IF NOT EXISTS plans (
    plan_id       INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id       INTEGER NOT NULL REFERENCES users(id),
    goal_id       INTEGER,
    data          TEXT NOT NULL,        -- weeks of sessions (structure; targets filled in when shown)
    active        INTEGER NOT NULL DEFAULT 1,
    created_at    REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS plans_user ON plans (user_id, active);
CREATE TABLE IF NOT EXISTS plan_done (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    session_id    TEXT NOT NULL,        -- ticked off by hand (off-bike sessions, or a ride we didn't see)
    at            REAL NOT NULL,
    PRIMARY KEY (user_id, session_id)
);

-- The AI coach (backend/coach.py): its saved words, by the hash of the facts they were written from ...
CREATE TABLE IF NOT EXISTS coach_texts (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    key           TEXT NOT NULL,        -- what it's for: ride:<ride_id>
    input_hash    TEXT NOT NULL,
    output        TEXT NOT NULL,        -- JSON {"ok", "headline", "story"} or {"ok": false, "why"}
    created_at    REAL NOT NULL,
    PRIMARY KEY (user_id, key)
);
-- ... and every call it made, with its tokens and cost.
CREATE TABLE IF NOT EXISTS coach_usage (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    key           TEXT NOT NULL,
    model         TEXT NOT NULL,
    input_tokens  INTEGER, output_tokens INTEGER, cache_read INTEGER, cache_write INTEGER,
    cost_usd      REAL,
    seconds       REAL,
    ok            INTEGER,
    at            REAL NOT NULL
);
-- The coach you can ask anything (backend/coach_chat.py): the conversation (rider's questions are kept, for the rider
-- only, so we learn what riders ask) ...
CREATE TABLE IF NOT EXISTS coach_chat (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id       INTEGER NOT NULL REFERENCES users(id),
    thread        INTEGER NOT NULL DEFAULT 1,
    role          TEXT NOT NULL,        -- rider | coach | start (a new conversation)
    text          TEXT NOT NULL,
    data          TEXT,                 -- JSON: charts, actions, advice ids, the ride asked about
    status        TEXT NOT NULL,        -- working | done | failed
    progress      TEXT,                 -- while working: what the coach is looking at
    at            REAL NOT NULL
);
CREATE INDEX IF NOT EXISTS coach_chat_user ON coach_chat (user_id, thread, id);
-- ... notes it keeps about the rider (each one the rider can see and delete) ...
CREATE TABLE IF NOT EXISTS coach_memory (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id       INTEGER NOT NULL REFERENCES users(id),
    note          TEXT NOT NULL,
    at            REAL NOT NULL
);
-- ... advice it follows up on after each ride (open | done | dropped | replaced) ...
CREATE TABLE IF NOT EXISTS coach_advice (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id       INTEGER NOT NULL REFERENCES users(id),
    chat_id       INTEGER,
    data          TEXT NOT NULL,        -- title, do, why, measure, want, where, kind, baseline
    status        TEXT NOT NULL,
    checked       TEXT,                 -- the last ride it checked in on
    at            REAL NOT NULL
);
-- ... and plan changes it proposed, waiting for the rider's OK (open | accepted | declined | failed).
CREATE TABLE IF NOT EXISTS coach_actions (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id       INTEGER NOT NULL REFERENCES users(id),
    chat_id       INTEGER,
    data          TEXT NOT NULL,
    status        TEXT NOT NULL,
    at            REAL NOT NULL
);
-- How a ride felt, the one tap the rider gives after it (feeds the next days' plan).
CREATE TABLE IF NOT EXISTS ride_feel (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    ride_id       TEXT NOT NULL,
    feel          TEXT NOT NULL,        -- easy | good | hard | wrecked
    hurts         INTEGER NOT NULL DEFAULT 0,
    at            REAL NOT NULL,
    PRIMARY KEY (user_id, ride_id)
);

-- A ride the rider moved by hand: it counts as this session (session_id), or as none (NULL). Rides without a
-- row here are counted automatically, by what they contained (rideengine/analysis/train.py).
CREATE TABLE IF NOT EXISTS plan_matches (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    ride_id       TEXT NOT NULL,
    session_id    TEXT,
    at            REAL NOT NULL,
    PRIMARY KEY (user_id, ride_id)
);

-- Recovery and fitness readings (VO2 max, HRV, resting heart rate, Cardio Recovery). Never shared.
CREATE TABLE IF NOT EXISTS metrics (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    provider      TEXT NOT NULL,
    external_id   TEXT NOT NULL,        -- the provider's id for the reading (HealthKit sample uuid)
    kind          TEXT NOT NULL,        -- rideengine.analysis.wellness.KINDS
    t             REAL NOT NULL,
    value         REAL NOT NULL,
    source        TEXT NOT NULL,
    received_at   REAL NOT NULL,
    PRIMARY KEY (user_id, provider, external_id)
);
CREATE INDEX IF NOT EXISTS metrics_kind ON metrics (user_id, kind, t);

-- Insights (backend/insights.py). Everything below is derived from the rides and can be rebuilt.
CREATE TABLE IF NOT EXISTS ride_features (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    ride_id       TEXT NOT NULL,
    start_t       REAL NOT NULL,
    data          TEXT NOT NULL,        -- rideengine.analysis.features.extract(ride)
    PRIMARY KEY (user_id, ride_id)
);
CREATE TABLE IF NOT EXISTS routes (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    route_id      TEXT NOT NULL,        -- stable once made
    auto_name     TEXT,
    custom_name   TEXT,                 -- the rider's own name, if they gave one
    data          TEXT NOT NULL,        -- grid cells, length, loop, home flags
    created_at    REAL NOT NULL,
    PRIMARY KEY (user_id, route_id)
);
CREATE TABLE IF NOT EXISTS route_laps (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    route_id      TEXT NOT NULL,
    ride_id       TEXT NOT NULL,
    start_t       REAL NOT NULL,
    data          TEXT NOT NULL,
    PRIMARY KEY (user_id, route_id, ride_id)
);
CREATE INDEX IF NOT EXISTS route_laps_ride ON route_laps (user_id, ride_id);
CREATE TABLE IF NOT EXISTS climbs (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    climb_id      TEXT NOT NULL,        -- stable once made
    auto_name     TEXT,
    custom_name   TEXT,
    data          TEXT NOT NULL,        -- start/finish gates, length, gain, path
    created_at    REAL NOT NULL,
    PRIMARY KEY (user_id, climb_id)
);
CREATE TABLE IF NOT EXISTS climb_attempts (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    climb_id      TEXT NOT NULL,
    ride_id       TEXT NOT NULL,
    at_t          REAL NOT NULL,        -- when the attempt started (a ride can go up twice)
    data          TEXT NOT NULL,
    PRIMARY KEY (user_id, climb_id, at_t)
);
CREATE INDEX IF NOT EXISTS climb_attempts_ride ON climb_attempts (user_id, ride_id);
CREATE TABLE IF NOT EXISTS ride_notes (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    ride_id       TEXT NOT NULL,
    start_t       REAL NOT NULL,
    data          TEXT NOT NULL,        -- what's notable, as of the ride
    PRIMARY KEY (user_id, ride_id)
);
CREATE TABLE IF NOT EXISTS courses (
    course_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id       INTEGER NOT NULL REFERENCES users(id),
    name          TEXT NOT NULL,
    source        TEXT,                 -- ridewithgps, komoot, gpx, ride
    link          TEXT,                 -- where the rider found it, when the file says
    created_at    REAL NOT NULL,
    status        TEXT NOT NULL,        -- checking, ready, failed
    error         TEXT,
    report        TEXT,                 -- the route check (rideengine/routes/check.py), JSON
    file          TEXT NOT NULL         -- the original GPX, kept on disk
);
CREATE INDEX IF NOT EXISTS courses_user ON courses(user_id, created_at);
CREATE TABLE IF NOT EXISTS course_versions (
    course_id     INTEGER NOT NULL REFERENCES courses(course_id) ON DELETE CASCADE,
    n             INTEGER NOT NULL,     -- 0 is the route as it came in; each tuning adds one
    file          TEXT NOT NULL,        -- this version's GPX
    change        TEXT NOT NULL,        -- what it did, in words ("10.2 km shorter: ...")
    op            TEXT NOT NULL,        -- the operation, JSON ({"op": "length", "km": -10})
    report        TEXT,                 -- its route check
    created_at    REAL NOT NULL,
    PRIMARY KEY (course_id, n)
);
CREATE TABLE IF NOT EXISTS insight_state (
    user_id       INTEGER PRIMARY KEY REFERENCES users(id),
    dirty_from    REAL,                 -- notes from this time on need redoing (NULL: all up to date)
    gen           INTEGER NOT NULL DEFAULT 0,   -- bumped on every ride change
    updated_at    REAL
);

-- The week as it was last laid out (train.plan_today: days, leftovers, sessions let go), to tell what changed.
-- The week as the rider was shown it (service._settle_week): rides count against it, and a session a ride counts
-- for keeps its version for good. {session_id: session}, compressed.
CREATE TABLE IF NOT EXISTS plan_weeks (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    week_start    TEXT NOT NULL,
    data          BLOB NOT NULL,
    at            REAL NOT NULL,
    PRIMARY KEY (user_id, week_start)
);
CREATE TABLE IF NOT EXISTS plan_snapshots (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    week_start    TEXT NOT NULL,
    data          TEXT NOT NULL,
    at            REAL NOT NULL,
    PRIMARY KEY (user_id, week_start)
);

-- The Sunday review's proposed changes and what became of them (rideengine/analysis/review.py): small ones apply
-- on their own ("applied"); big ones wait for the rider ("accepted" and applied, or "declined").
CREATE TABLE IF NOT EXISTS plan_proposals (
    user_id       INTEGER NOT NULL REFERENCES users(id),
    id            TEXT NOT NULL,
    status        TEXT NOT NULL,
    at            REAL NOT NULL,
    PRIMARY KEY (user_id, id)
);

-- Each time the week re-plans itself after new information (docs/train-method.md "When the plan changes"):
-- what changed and why, in a line the rider sees once.
CREATE TABLE IF NOT EXISTS plan_changes (
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id       INTEGER NOT NULL REFERENCES users(id),
    week_start    TEXT NOT NULL,
    data          TEXT NOT NULL,        -- {"items": [...], "line": "...", "reason": "..."}
    at            REAL NOT NULL,
    seen          INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS oauth_states (       -- a sign-in with a provider in progress (10 minutes)
    state         TEXT PRIMARY KEY,
    user_id       INTEGER NOT NULL REFERENCES users(id),
    provider      TEXT NOT NULL,
    verifier      BLOB NOT NULL,        -- PKCE code verifier, encrypted (crypto.Vault)
    created_at    REAL NOT NULL
);
CREATE TABLE IF NOT EXISTS provider_accounts (  -- whose account a provider's push is about (Garmin's user id)
    provider      TEXT NOT NULL,
    account_id    TEXT NOT NULL,
    user_id       INTEGER NOT NULL REFERENCES users(id),
    created_at    REAL NOT NULL,
    PRIMARY KEY (provider, account_id)
);
CREATE TABLE IF NOT EXISTS push_inbox (         -- a provider's push, kept until handled (answer first, work after)
    id            INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id       INTEGER NOT NULL REFERENCES users(id),
    provider      TEXT NOT NULL,
    kind          TEXT NOT NULL,        -- activityFiles | activityDetails | deregistrations | userPermissionsChange
    body          TEXT NOT NULL,        -- the one item, as JSON
    received_at   REAL NOT NULL,
    tries         INTEGER NOT NULL DEFAULT 0,
    done_at       REAL,
    result        TEXT
);
"""

# Columns added after the first release of a table: (table, column, definition).
MIGRATIONS = [
    ("users", "tz", "TEXT"),        # the rider's IANA time zone, e.g. America/Toronto
    ("users", "display_name", "TEXT"),  # shown on the rider card
    ("users", "avatar", "TEXT"),        # avatar spec as JSON (rideengine/card/avatar.py)
    ("users", "ftp", "REAL"),           # the rider's own FTP in watts, if they gave one
    ("users", "calendar_token", "TEXT"),  # secret in the training calendar feed's address
    ("courses", "plan", "TEXT"),
    ("users", "home", "TEXT"),          # home the rider set, JSON {"lat", "lon", "label"}; else from their rides        # generated routes: what was asked and why this one, JSON
    ("rides", "brief", "TEXT"),         # the ride without its samples (service.brief): what the ride list needs
    ("users", "ai_personal", "INTEGER DEFAULT 0"),  # personal-use AI: this rider's data may go to the AI coach
    ("ride_feel", "ftp_w", "REAL"),     # hard rides: the watts the targets started from when it was ridden
    ("plan_proposals", "data", "TEXT"),  # the proposal as it was decided, so the review keeps showing it
    ("users", "zone2", "TEXT"),         # the rider's own zone 2 range, "126-138"; NULL is worked out (zone2.py)
    ("users", "brief_at", "TEXT"),      # the morning brief's time, "HH:MM" in the rider's time zone; NULL is 06:00
    ("ride_feel", "under", "TEXT"),     # a hard ride whose main reps were under its targets: JSON {"w", "target"}
    ("users", "ai_consent_at", "REAL"),      # when the rider turned the coach on in the app (opt-in, coach.CONSENT)
    ("users", "ai_consent_wording", "TEXT"),  # the id of the words they agreed to
    ("users", "ai_off_at", "REAL"),          # when they last turned it off
]


def connect(path: str) -> sqlite3.Connection:
    conn = sqlite3.connect(path, check_same_thread=False, isolation_level=None)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    conn.execute("PRAGMA journal_mode = WAL")
    conn.executescript(SCHEMA)
    for table, column, definition in MIGRATIONS:
        have = {r["name"] for r in conn.execute(f"PRAGMA table_info({table})")}
        if column not in have:
            conn.execute(f"ALTER TABLE {table} ADD COLUMN {column} {definition}")
    return conn


# Rides' and recordings' JSON (every sample, every field named) is stored compressed: about a sixth of the size.
# Rows written before 20 Nov 2026 are plain text; unpack reads both, `python -m backend compact` converts them.
def pack(text: str) -> bytes:
    return zlib.compress(text.encode("utf-8"), 6)


def unpack(value) -> str:
    return zlib.decompress(value).decode("utf-8") if isinstance(value, (bytes, memoryview)) else value


def now() -> float:
    return time.time()
