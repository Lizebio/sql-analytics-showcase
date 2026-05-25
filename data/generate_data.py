"""
generate_data.py — Synthetic Contact Centre Dataset
====================================================
Generates a realistic call centre database modelled on the kind of
operational data I worked with at Grupo Elo and Tel Contact Center.

Schema:
  dim_agents  — agent master data
  dim_queues  — queue / skill types
  fact_calls  — one row per call (main fact table, ~15,000 rows)

Run: python data/generate_data.py
Output: data/callcentre.db (SQLite)
"""

import sqlite3, random, math
import numpy as np
from pathlib import Path
from datetime import datetime, timedelta, date

np.random.seed(7)
random.seed(7)

DB_PATH = Path(__file__).parent / "callcentre.db"

# ── Reference data ──────────────────────────────────────────────────────
AGENT_NAMES = [
    ("Aoife","Murphy"),("Cian","O'Brien"),("Siobhan","Kelly"),("Declan","Walsh"),
    ("Niamh","Ryan"),("Conor","Smith"),("Aisling","O'Connor"),("Seán","Byrne"),
    ("Roisin","Doyle"),("Fionn","Nolan"),("Laura","McCarthy"),("Patrick","Daly"),
    ("Emma","Clarke"),("Liam","Quinn"),("Sarah","Hughes"),("Brian","Gallagher"),
    ("Ciara","O'Sullivan"),("Mark","Brennan"),("Rachel","Farrell"),("David","Carroll"),
]

QUEUES = [
    (1,"Sales","Outbound sales and upsell calls","Sales"),
    (2,"Technical Support","First-line technical troubleshooting","Support"),
    (3,"Billing","Billing queries and payment arrangements","Operations"),
    (4,"Retention","At-risk customer handling","Sales"),
    (5,"General Enquiries","Non-specific inbound queries","Operations"),
]

TEAMS   = ["Team Alpha","Team Beta","Team Gamma","Team Delta"]
LEVELS  = ["Junior","Mid","Senior"]
SHIFTS  = ["Morning","Afternoon","Evening"]

# ── DB setup ─────────────────────────────────────────────────────────────
conn = sqlite3.connect(DB_PATH)
conn.executescript("""
DROP TABLE IF EXISTS fact_calls;
DROP TABLE IF EXISTS dim_agents;
DROP TABLE IF EXISTS dim_queues;

CREATE TABLE dim_agents (
    agent_id        INTEGER PRIMARY KEY,
    first_name      TEXT,
    last_name       TEXT,
    team            TEXT,
    level           TEXT,
    shift           TEXT,
    hire_date       TEXT,
    target_calls    INTEGER,   -- daily calls target
    target_aht      INTEGER    -- target avg handle time (seconds)
);

CREATE TABLE dim_queues (
    queue_id        INTEGER PRIMARY KEY,
    queue_name      TEXT,
    description     TEXT,
    department      TEXT
);

CREATE TABLE fact_calls (
    call_id         INTEGER PRIMARY KEY AUTOINCREMENT,
    agent_id        INTEGER NOT NULL REFERENCES dim_agents(agent_id),
    queue_id        INTEGER NOT NULL REFERENCES dim_queues(queue_id),
    call_date       TEXT NOT NULL,   -- YYYY-MM-DD
    call_hour       INTEGER,         -- 0-23
    day_of_week     TEXT,
    is_weekend      INTEGER,
    duration_sec    INTEGER,         -- total call duration
    wait_time_sec   INTEGER,         -- time in queue before agent
    handle_time_sec INTEGER,         -- actual handle time (talk + wrap)
    was_abandoned   INTEGER,         -- 1 if customer hung up in queue
    was_resolved    INTEGER,         -- 1 if issue resolved on first contact
    nps_score       INTEGER,         -- 1-10, NULL if not surveyed (~60% response)
    transfer_count  INTEGER,         -- number of times call was transferred
    call_type       TEXT             -- 'Inbound'/'Outbound'
);
""")

# ── Insert queues ──────────────────────────────────────────────────────
conn.executemany(
    "INSERT INTO dim_queues VALUES (?,?,?,?)", QUEUES
)

# ── Insert agents ──────────────────────────────────────────────────────
agents = []
for i, (fn, ln) in enumerate(AGENT_NAMES, start=1):
    level    = random.choice(LEVELS)
    hire_dt  = date(2021,1,1) + timedelta(days=random.randint(0, 900))
    target   = {"Junior":40,"Mid":55,"Senior":65}[level]
    agents.append((
        i, fn, ln,
        random.choice(TEAMS),
        level,
        random.choice(SHIFTS),
        hire_dt.isoformat(),
        target,
        {"Junior":380,"Mid":310,"Senior":260}[level],
    ))
conn.executemany("INSERT INTO dim_agents VALUES (?,?,?,?,?,?,?,?,?)", agents)

# ── Generate calls (15 months, Jan 2024 – Mar 2025) ───────────────────
start = date(2024, 1, 1)
end   = date(2025, 3, 31)
calls = []

# Agent performance profiles — some consistently good, some inconsistent
perf = {a[0]: np.random.uniform(0.7, 1.3) for a in agents}   # AHT multiplier
res  = {a[0]: np.random.uniform(0.55, 0.95) for a in agents} # FCR rate

day = start
while day <= end:
    dow = day.strftime("%A")
    is_we = int(day.weekday() >= 5)
    # fewer calls on weekends
    n_calls = random.randint(180, 320) if not is_we else random.randint(40, 90)

    for _ in range(n_calls):
        agent   = random.choice(agents)
        aid     = agent[0]
        queue   = random.choice(QUEUES)
        qid     = queue[0]
        hour    = int(np.random.choice(
            range(8,21),
            p=[0.04,0.07,0.09,0.10,0.10,0.09,0.08,0.08,0.07,0.08,0.08,0.07,0.05]
        ))

        # Wait time — longer at peak hours (12-14)
        peak = 1.5 if 12 <= hour <= 14 else 1.0
        wait = max(5, int(np.random.exponential(45 * peak)))

        # Abandoned if wait > 3 min (~12% overall)
        abandoned = int(wait > 180 and random.random() < 0.55)

        if abandoned:
            handle = 0
            duration = wait
            resolved = 0
            nps = None
            transfers = 0
            ctype = "Inbound"
        else:
            base_aht = 300 * perf[aid]
            handle   = max(30, int(np.random.normal(base_aht, base_aht * 0.3)))
            duration = wait + handle
            resolved = int(random.random() < res[aid])
            # NPS only asked on ~60% of calls
            nps = random.randint(1,10) if random.random() < 0.60 else None
            # NPS correlates with resolution
            if nps and resolved:
                nps = max(nps, random.randint(5,10))
            transfers = 0 if resolved else random.randint(0,2)
            ctype = random.choice(["Inbound","Inbound","Inbound","Outbound"])

        calls.append((
            aid, qid,
            day.isoformat(), hour, dow, is_we,
            duration, wait, handle,
            abandoned, resolved, nps, transfers, ctype
        ))

    day += timedelta(days=1)

conn.executemany("""
    INSERT INTO fact_calls
    (agent_id,queue_id,call_date,call_hour,day_of_week,is_weekend,
     duration_sec,wait_time_sec,handle_time_sec,was_abandoned,
     was_resolved,nps_score,transfer_count,call_type)
    VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)
""", calls)

conn.commit()
n = conn.execute("SELECT COUNT(*) FROM fact_calls").fetchone()[0]
print(f"Done. {n:,} calls generated → {DB_PATH}")
conn.close()
