-- ============================================================
-- schema.sql — Call Centre Analytics Database
-- Standard SQL (SQLite + SQL Server + PostgreSQL compatible)
-- ============================================================

CREATE TABLE IF NOT EXISTS dim_agents (
    agent_id        INTEGER PRIMARY KEY,
    first_name      TEXT        NOT NULL,
    last_name       TEXT        NOT NULL,
    team            TEXT,
    level           TEXT,                   -- 'Junior' | 'Mid' | 'Senior'
    shift           TEXT,                   -- 'Morning' | 'Afternoon' | 'Evening'
    hire_date       TEXT,                   -- ISO date
    target_calls    INTEGER,                -- daily call volume target
    target_aht      INTEGER                 -- target avg handle time (seconds)
);

CREATE TABLE IF NOT EXISTS dim_queues (
    queue_id        INTEGER PRIMARY KEY,
    queue_name      TEXT        NOT NULL,
    description     TEXT,
    department      TEXT
);

CREATE TABLE IF NOT EXISTS fact_calls (
    call_id         INTEGER PRIMARY KEY AUTOINCREMENT,
    agent_id        INTEGER NOT NULL REFERENCES dim_agents(agent_id),
    queue_id        INTEGER NOT NULL REFERENCES dim_queues(queue_id),
    call_date       TEXT    NOT NULL,
    call_hour       INTEGER,
    day_of_week     TEXT,
    is_weekend      INTEGER,                -- 0/1
    duration_sec    INTEGER,
    wait_time_sec   INTEGER,
    handle_time_sec INTEGER,
    was_abandoned   INTEGER,                -- 0/1
    was_resolved    INTEGER,                -- 0/1 first-contact resolution
    nps_score       INTEGER,                -- 1-10, NULL if not surveyed
    transfer_count  INTEGER,
    call_type       TEXT                    -- 'Inbound' | 'Outbound'
);

-- Useful indexes
CREATE INDEX IF NOT EXISTS idx_calls_date    ON fact_calls(call_date);
CREATE INDEX IF NOT EXISTS idx_calls_agent   ON fact_calls(agent_id);
CREATE INDEX IF NOT EXISTS idx_calls_queue   ON fact_calls(queue_id);
