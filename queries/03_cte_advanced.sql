-- ============================================================
-- 03_cte_advanced.sql — Complex CTEs & Business Logic
-- ============================================================
-- Multi-step CTEs that build analysis layer by layer.
-- This mirrors the kind of reports I built for management at
-- Grupo Elo — where raw data needs several transformation
-- steps before it becomes a readable business metric.
-- ============================================================


-- ── Agent Efficiency Score (composite KPI) ────────────────────────────────
-- Combines FCR, AHT, NPS and abandonment into a single 0-100 score.
-- Each metric is normalised then weighted.
WITH agent_raw AS (
    SELECT
        a.agent_id,
        a.first_name || ' ' || a.last_name  AS agent_name,
        a.team,
        a.level,
        a.target_aht,
        COUNT(c.call_id)                    AS total_calls,
        AVG(c.handle_time_sec)  FILTER (WHERE c.was_abandoned=0) AS avg_aht,
        SUM(c.was_resolved) * 1.0 /
            NULLIF(COUNT(*) FILTER (WHERE c.was_abandoned=0),0)  AS fcr_rate,
        AVG(c.nps_score)                    AS avg_nps,
        SUM(c.was_abandoned) * 1.0 / COUNT(*) AS abandon_rate,
        AVG(c.transfer_count) FILTER (WHERE c.was_abandoned=0)   AS avg_transfers
    FROM fact_calls c
    JOIN dim_agents a ON c.agent_id = a.agent_id
    GROUP BY a.agent_id, a.first_name, a.last_name, a.team, a.level, a.target_aht
),
-- Normalise each metric to 0-1 scale (min-max normalisation)
normalised AS (
    SELECT *,
        -- AHT: lower is better — compare against target
        CASE WHEN avg_aht <= target_aht THEN 1.0
             ELSE ROUND(target_aht * 1.0 / avg_aht, 3)
        END                         AS aht_score,
        -- FCR: higher is better
        ROUND(fcr_rate, 3)          AS fcr_score,
        -- NPS: scale 1-10 → 0-1
        ROUND((avg_nps - 1) / 9.0, 3)  AS nps_score_norm,
        -- Abandon rate: lower is better
        ROUND(1.0 - abandon_rate, 3)   AS abandon_score
    FROM agent_raw
)
SELECT
    agent_name,
    team,
    level,
    total_calls,
    ROUND(avg_aht, 0)           AS avg_aht_sec,
    ROUND(fcr_rate * 100, 1)    AS fcr_pct,
    ROUND(avg_nps, 2)           AS avg_nps,
    ROUND(abandon_rate * 100, 1) AS abandon_pct,
    -- Weighted composite score (weights reflect business priorities)
    ROUND((
        fcr_score     * 0.40 +   -- FCR is the most important metric
        aht_score     * 0.25 +   -- Efficiency matters but not at quality expense
        nps_score_norm * 0.25 +  -- Customer perception
        abandon_score  * 0.10    -- Partially outside agent control
    ) * 100, 1)                 AS efficiency_score,
    RANK() OVER (ORDER BY
        fcr_score * 0.40 + aht_score * 0.25 +
        nps_score_norm * 0.25 + abandon_score * 0.10 DESC
    )                           AS overall_rank
FROM normalised
ORDER BY efficiency_score DESC;


-- ── Hourly Traffic Pattern (pivot-style) ──────────────────────────────────
-- Shows call volume and wait time by hour of day.
-- In SQL Server I'd use PIVOT — in standard SQL, CASE WHEN achieves the same.
WITH hourly AS (
    SELECT
        call_hour,
        day_of_week,
        COUNT(*)                                        AS calls,
        ROUND(AVG(wait_time_sec)FILTER(WHERE was_abandoned=0),0) AS avg_wait,
        SUM(was_abandoned) * 100.0 / COUNT(*)           AS abandon_pct
    FROM fact_calls
    GROUP BY call_hour, day_of_week
)
SELECT
    call_hour,
    -- Calls by weekday
    ROUND(AVG(calls) FILTER (WHERE day_of_week='Monday'),    0) AS Mon,
    ROUND(AVG(calls) FILTER (WHERE day_of_week='Tuesday'),   0) AS Tue,
    ROUND(AVG(calls) FILTER (WHERE day_of_week='Wednesday'), 0) AS Wed,
    ROUND(AVG(calls) FILTER (WHERE day_of_week='Thursday'),  0) AS Thu,
    ROUND(AVG(calls) FILTER (WHERE day_of_week='Friday'),    0) AS Fri,
    ROUND(AVG(calls) FILTER (WHERE day_of_week='Saturday'),  0) AS Sat,
    ROUND(AVG(calls) FILTER (WHERE day_of_week='Sunday'),    0) AS Sun,
    ROUND(AVG(avg_wait), 0)                                      AS avg_wait_all_days
FROM hourly
GROUP BY call_hour
ORDER BY call_hour;


-- ── Agent Tenure Cohort Analysis ──────────────────────────────────────────
-- Do newer agents underperform vs experienced ones? By how much?
-- Cohort = year of hire. Compares FCR and AHT across hire cohorts.
WITH cohorts AS (
    SELECT
        SUBSTR(a.hire_date, 1, 4)               AS hire_year,
        a.level,
        COUNT(DISTINCT a.agent_id)              AS agents_in_cohort,
        COUNT(c.call_id)                        AS total_calls,
        ROUND(AVG(c.handle_time_sec) FILTER (WHERE c.was_abandoned=0), 0) AS avg_aht_sec,
        ROUND(SUM(c.was_resolved) * 100.0 /
              NULLIF(COUNT(*) FILTER (WHERE c.was_abandoned=0),0), 1)     AS fcr_pct,
        ROUND(AVG(c.nps_score), 2)              AS avg_nps,
        -- Compare each cohort's AHT to the overall average
        ROUND(AVG(c.handle_time_sec) FILTER (WHERE c.was_abandoned=0)
              - AVG(AVG(c.handle_time_sec) FILTER (WHERE c.was_abandoned=0))
                OVER (), 0)                     AS aht_vs_avg
    FROM fact_calls c
    JOIN dim_agents a ON c.agent_id = a.agent_id
    GROUP BY SUBSTR(a.hire_date, 1, 4), a.level
)
SELECT *
FROM cohorts
ORDER BY hire_year, level;


-- ── Escalation Risk Flagging ───────────────────────────────────────────────
-- Identifies calls that are likely dissatisfied customers:
-- long wait + not resolved + low NPS + multiple transfers.
-- This is the kind of query used to feed a priority callback list.
SELECT
    c.call_id,
    c.call_date,
    a.first_name || ' ' || a.last_name  AS agent_name,
    q.queue_name,
    c.wait_time_sec,
    c.handle_time_sec,
    c.nps_score,
    c.transfer_count,
    c.was_resolved,
    -- Risk score (higher = more likely dissatisfied)
    (
        CASE WHEN c.nps_score  <= 4              THEN 3 ELSE 0 END +
        CASE WHEN c.was_resolved = 0             THEN 2 ELSE 0 END +
        CASE WHEN c.transfer_count >= 2          THEN 2 ELSE 0 END +
        CASE WHEN c.wait_time_sec > 180          THEN 1 ELSE 0 END +
        CASE WHEN c.handle_time_sec > 600        THEN 1 ELSE 0 END
    )                                   AS risk_score,
    CASE
        WHEN (CASE WHEN c.nps_score<=4 THEN 3 ELSE 0 END +
              CASE WHEN c.was_resolved=0 THEN 2 ELSE 0 END +
              CASE WHEN c.transfer_count>=2 THEN 2 ELSE 0 END +
              CASE WHEN c.wait_time_sec>180 THEN 1 ELSE 0 END +
              CASE WHEN c.handle_time_sec>600 THEN 1 ELSE 0 END) >= 6 THEN 'HIGH'
        WHEN (CASE WHEN c.nps_score<=4 THEN 3 ELSE 0 END +
              CASE WHEN c.was_resolved=0 THEN 2 ELSE 0 END +
              CASE WHEN c.transfer_count>=2 THEN 2 ELSE 0 END +
              CASE WHEN c.wait_time_sec>180 THEN 1 ELSE 0 END +
              CASE WHEN c.handle_time_sec>600 THEN 1 ELSE 0 END) >= 4 THEN 'MEDIUM'
        ELSE 'LOW'
    END                                 AS risk_level
FROM fact_calls c
JOIN dim_agents a ON c.agent_id = a.agent_id
JOIN dim_queues q ON c.queue_id = q.queue_id
WHERE c.was_abandoned = 0
  AND c.nps_score IS NOT NULL
ORDER BY risk_score DESC
LIMIT 50;
