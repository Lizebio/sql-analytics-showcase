-- ============================================================
-- 01_kpi_overview.sql — Executive KPI Dashboard
-- ============================================================
-- The first thing any MIS analyst builds: a top-level snapshot
-- that managers can read in 30 seconds.
-- ============================================================


-- ── Overall Contact Centre KPIs ───────────────────────────────────────────
SELECT
    COUNT(*)                                                    AS total_calls,
    COUNT(*) FILTER (WHERE call_type = 'Inbound')              AS inbound_calls,
    COUNT(*) FILTER (WHERE call_type = 'Outbound')             AS outbound_calls,
    ROUND(AVG(wait_time_sec)   FILTER (WHERE was_abandoned=0), 1) AS avg_wait_sec,
    ROUND(AVG(handle_time_sec) FILTER (WHERE was_abandoned=0), 1) AS avg_handle_sec,
    ROUND(SUM(was_abandoned) * 100.0 / COUNT(*), 2)            AS abandonment_rate_pct,
    ROUND(SUM(was_resolved)  * 100.0 /
          NULLIF(COUNT(*) FILTER (WHERE was_abandoned=0),0), 2) AS fcr_rate_pct,
    ROUND(AVG(nps_score), 2)                                   AS avg_nps
FROM fact_calls;


-- ── SLA Compliance (calls answered within 20 seconds) ────────────────────
-- Industry standard: 80% of calls answered within 20s (the "80/20 rule")
SELECT
    COUNT(*)                                                    AS total_inbound,
    COUNT(*) FILTER (WHERE wait_time_sec <= 20 AND was_abandoned=0) AS answered_within_sla,
    ROUND(
        COUNT(*) FILTER (WHERE wait_time_sec <= 20 AND was_abandoned=0)
        * 100.0 / NULLIF(COUNT(*) FILTER (WHERE was_abandoned=0), 0)
    , 1)                                                        AS sla_compliance_pct,
    '80% target'                                               AS industry_target
FROM fact_calls
WHERE call_type = 'Inbound';


-- ── KPIs by Queue ─────────────────────────────────────────────────────────
SELECT
    q.queue_name,
    COUNT(*)                                                    AS total_calls,
    ROUND(AVG(c.handle_time_sec) FILTER (WHERE c.was_abandoned=0), 0) AS avg_aht_sec,
    ROUND(SUM(c.was_abandoned) * 100.0 / COUNT(*), 1)          AS abandon_pct,
    ROUND(SUM(c.was_resolved)  * 100.0 /
          NULLIF(COUNT(*) FILTER (WHERE c.was_abandoned=0),0), 1) AS fcr_pct,
    ROUND(AVG(c.nps_score), 2)                                 AS avg_nps
FROM fact_calls c
JOIN dim_queues q ON c.queue_id = q.queue_id
GROUP BY q.queue_name
ORDER BY total_calls DESC;
