-- ============================================================
-- 05_optimisation.sql — Query Optimisation Examples
-- ============================================================
-- Shows before/after of common SQL performance anti-patterns.
-- At Grupo Elo, optimising slow queries was a big part of my job.
-- These examples document real patterns I fixed in production
-- (table names changed, logic preserved).
-- ============================================================


-- ── Anti-pattern 1: Function in WHERE clause kills index usage ────────────
-- BAD: wrapping a column in a function prevents index use → full table scan
-- YEAR(call_date) = 2024  ← SQL Server can't use index on call_date

-- BEFORE (slow):
SELECT COUNT(*) FROM fact_calls
WHERE STRFTIME('%Y', call_date) = '2024';

-- AFTER (index-friendly range scan):
SELECT COUNT(*) FROM fact_calls
WHERE call_date >= '2024-01-01'
  AND call_date <  '2025-01-01';

-- Why it matters: on 10M rows, the BAD version does a full scan.
-- The GOOD version uses the index on call_date → 100x faster.


-- ── Anti-pattern 2: SELECT * in production queries ────────────────────────
-- Every column you select travels across the network and into memory.

-- BEFORE: SELECT * FROM fact_calls c JOIN dim_agents a ...
-- (pulls all 14+ columns even when you need 4)

-- AFTER: explicit columns only
SELECT
    c.call_id,
    c.call_date,
    c.handle_time_sec,
    c.nps_score
FROM fact_calls c
WHERE c.call_date >= '2024-06-01';


-- ── Anti-pattern 3: Correlated subquery vs JOIN ────────────────────────────
-- A correlated subquery runs once per row — O(n²) complexity.

-- BEFORE (slow on large tables):
SELECT
    call_id,
    call_date,
    agent_id,
    (SELECT first_name || ' ' || last_name
     FROM dim_agents
     WHERE agent_id = fact_calls.agent_id) AS agent_name  -- runs N times!
FROM fact_calls
LIMIT 100;

-- AFTER (JOIN runs once):
SELECT
    c.call_id,
    c.call_date,
    a.first_name || ' ' || a.last_name  AS agent_name
FROM fact_calls c
JOIN dim_agents a ON c.agent_id = a.agent_id
LIMIT 100;


-- ── Anti-pattern 4: NOT IN vs NOT EXISTS ─────────────────────────────────
-- NOT IN fails silently if the subquery contains NULLs.
-- NOT EXISTS is safer and often faster.

-- BEFORE (risky):
SELECT agent_id FROM dim_agents
WHERE agent_id NOT IN (
    SELECT agent_id FROM fact_calls WHERE call_date = '2024-06-15'
);
-- If any agent_id in fact_calls is NULL → returns empty result (SQL NULL logic)

-- AFTER (safe):
SELECT a.agent_id, a.first_name, a.last_name
FROM dim_agents a
WHERE NOT EXISTS (
    SELECT 1 FROM fact_calls c
    WHERE c.agent_id = a.agent_id
      AND c.call_date = '2024-06-15'
);


-- ── Optimised: Full Agent KPI Report ─────────────────────────────────────
-- This is the kind of query I'd tune before wiring to a Power BI report.
-- Uses a CTE to pre-aggregate, then joins — avoids repeated scans.
WITH agg AS (
    -- Single scan of fact_calls
    SELECT
        agent_id,
        COUNT(*)                                                AS calls,
        SUM(was_abandoned)                                      AS abandoned,
        SUM(CASE WHEN was_abandoned=0 AND was_resolved=1 THEN 1 ELSE 0 END) AS resolved,
        SUM(CASE WHEN was_abandoned=0 THEN handle_time_sec ELSE 0 END)      AS total_aht,
        COUNT(CASE WHEN was_abandoned=0 THEN 1 END)             AS answered,
        SUM(nps_score)                                          AS nps_sum,
        COUNT(nps_score)                                        AS nps_count
    FROM fact_calls
    WHERE call_date >= '2024-01-01'
    GROUP BY agent_id
)
SELECT
    a.first_name || ' ' || a.last_name      AS agent,
    a.team,
    a.level,
    ag.calls,
    ROUND(ag.abandoned * 100.0 / ag.calls, 1)       AS abandon_pct,
    ROUND(ag.resolved  * 100.0 / NULLIF(ag.answered,0), 1) AS fcr_pct,
    ROUND(ag.total_aht * 1.0   / NULLIF(ag.answered,0), 0) AS avg_aht_sec,
    ROUND(ag.nps_sum   * 1.0   / NULLIF(ag.nps_count,0), 2) AS avg_nps,
    -- vs target
    a.target_aht,
    ROUND(ag.total_aht * 1.0 / NULLIF(ag.answered,0), 0) - a.target_aht AS aht_vs_target
FROM agg ag
JOIN dim_agents a ON a.agent_id = ag.agent_id
ORDER BY fcr_pct DESC;
