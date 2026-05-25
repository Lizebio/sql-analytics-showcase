-- ============================================================
-- 02_window_functions.sql — Advanced Window Functions
-- ============================================================
-- RANK, DENSE_RANK, LAG, LEAD, RUNNING TOTALS, MOVING AVERAGES
-- These are the queries that separate mid-level SQL from senior SQL.
-- ============================================================


-- ── Agent Performance Ranking with RANK() ─────────────────────────────────
-- Ranks every agent by FCR rate within their team.
-- RANK() leaves gaps (1,2,2,4); DENSE_RANK() doesn't (1,2,2,3).
SELECT
    a.first_name || ' ' || a.last_name                          AS agent_name,
    a.team,
    a.level,
    COUNT(c.call_id)                                            AS total_calls,
    ROUND(AVG(c.handle_time_sec), 0)                           AS avg_aht_sec,
    ROUND(SUM(c.was_resolved) * 100.0 /
          NULLIF(COUNT(*) FILTER (WHERE c.was_abandoned=0),0), 1) AS fcr_pct,
    ROUND(AVG(c.nps_score), 2)                                 AS avg_nps,

    -- Overall rank by FCR across all agents
    RANK() OVER (
        ORDER BY SUM(c.was_resolved) * 1.0 / NULLIF(COUNT(*) FILTER (WHERE c.was_abandoned=0),1) DESC
    )                                                           AS overall_rank,

    -- Rank within team (partition)
    RANK() OVER (
        PARTITION BY a.team
        ORDER BY SUM(c.was_resolved) * 1.0 / NULLIF(COUNT(*) FILTER (WHERE c.was_abandoned=0),1) DESC
    )                                                           AS team_rank,

    -- Percentile position (0-100)
    ROUND(
        PERCENT_RANK() OVER (
            ORDER BY SUM(c.was_resolved) * 1.0 / NULLIF(COUNT(*) FILTER (WHERE c.was_abandoned=0),1)
        ) * 100
    , 0)                                                        AS percentile
FROM fact_calls c
JOIN dim_agents a ON c.agent_id = a.agent_id
WHERE c.was_abandoned = 0
GROUP BY c.agent_id, a.first_name, a.last_name, a.team, a.level
ORDER BY overall_rank;


-- ── 7-Day Moving Average of Call Volume ────────────────────────────────────
-- Smooths out day-to-day noise. Classic time-series technique.
WITH daily AS (
    SELECT
        call_date,
        COUNT(*)            AS calls,
        SUM(was_abandoned)  AS abandoned,
        ROUND(AVG(handle_time_sec) FILTER (WHERE was_abandoned=0), 1) AS avg_aht
    FROM fact_calls
    GROUP BY call_date
)
SELECT
    call_date,
    calls,
    avg_aht,
    -- 7-day rolling average (ROWS BETWEEN 6 PRECEDING AND CURRENT ROW)
    ROUND(AVG(calls) OVER (
        ORDER BY call_date
        ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
    ), 1)                                               AS calls_7d_avg,
    ROUND(AVG(avg_aht) OVER (
        ORDER BY call_date
        ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
    ), 1)                                               AS aht_7d_avg,
    -- Running total of calls (cumulative)
    SUM(calls) OVER (ORDER BY call_date)               AS cumulative_calls
FROM daily
ORDER BY call_date;


-- ── Month-over-Month Change with LAG() ────────────────────────────────────
-- LAG() lets you compare the current row to a previous one.
-- Essential for trend reporting.
WITH monthly AS (
    SELECT
        SUBSTR(call_date, 1, 7)     AS month,          -- 'YYYY-MM'
        COUNT(*)                    AS total_calls,
        ROUND(SUM(was_abandoned) * 100.0 / COUNT(*), 2) AS abandon_pct,
        ROUND(AVG(nps_score), 2)    AS avg_nps
    FROM fact_calls
    GROUP BY SUBSTR(call_date, 1, 7)
)
SELECT
    month,
    total_calls,
    abandon_pct,
    avg_nps,
    -- Previous month values
    LAG(total_calls)  OVER (ORDER BY month) AS prev_month_calls,
    LAG(avg_nps)      OVER (ORDER BY month) AS prev_month_nps,
    -- Absolute and % change
    total_calls - LAG(total_calls) OVER (ORDER BY month)  AS calls_change,
    ROUND(
        (total_calls - LAG(total_calls) OVER (ORDER BY month))
        * 100.0 / NULLIF(LAG(total_calls) OVER (ORDER BY month), 0)
    , 1)                                                   AS calls_change_pct,
    ROUND(avg_nps - LAG(avg_nps) OVER (ORDER BY month), 2) AS nps_change
FROM monthly
ORDER BY month;


-- ── Top/Bottom 5 Agents per Month (DENSE_RANK + CTE) ────────────────────
-- A classic reporting pattern: show top performers each month.
WITH monthly_perf AS (
    SELECT
        SUBSTR(c.call_date, 1, 7)                                    AS month,
        a.agent_id,
        a.first_name || ' ' || a.last_name                           AS agent_name,
        a.team,
        COUNT(c.call_id)                                              AS calls,
        ROUND(SUM(c.was_resolved) * 100.0 /
              NULLIF(COUNT(*) FILTER (WHERE c.was_abandoned=0), 0), 1) AS fcr_pct,
        ROUND(AVG(c.nps_score), 2)                                    AS avg_nps
    FROM fact_calls c
    JOIN dim_agents a ON c.agent_id = a.agent_id
    WHERE c.was_abandoned = 0
    GROUP BY month, c.agent_id, a.first_name, a.last_name, a.team
),
ranked AS (
    SELECT *,
        DENSE_RANK() OVER (PARTITION BY month ORDER BY fcr_pct DESC) AS rank_top,
        DENSE_RANK() OVER (PARTITION BY month ORDER BY fcr_pct ASC)  AS rank_bottom
    FROM monthly_perf
)
SELECT month, agent_name, team, calls, fcr_pct, avg_nps,
       'Top 5' AS category
FROM ranked WHERE rank_top <= 5
UNION ALL
SELECT month, agent_name, team, calls, fcr_pct, avg_nps,
       'Bottom 5'
FROM ranked WHERE rank_bottom <= 5
ORDER BY month, category, fcr_pct DESC;
