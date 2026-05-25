-- ============================================================
-- 04_stored_procedures.sql — Stored Procedures & Views
-- ============================================================
-- SQLite doesn't support stored procedures natively, so these
-- are written in SQL Server T-SQL syntax (my actual work stack
-- at Grupo Elo). The logic runs identically as plain queries
-- in SQLite — just remove the CREATE PROCEDURE wrapper.
--
-- Note for interviewers: in production I'd use SQL Server where
-- procedures live on the server, are pre-compiled for performance,
-- and can be called by Power BI, SSRS or application code.
-- ============================================================


-- ── VIEW: v_agent_daily_summary ───────────────────────────────────────────
-- Pre-aggregated view used by the Power BI dashboard.
-- Views encapsulate complex joins so report builders don't need to.
CREATE VIEW IF NOT EXISTS v_agent_daily_summary AS
SELECT
    c.call_date,
    a.agent_id,
    a.first_name || ' ' || a.last_name  AS agent_name,
    a.team,
    a.level,
    q.queue_name,
    COUNT(c.call_id)                    AS total_calls,
    SUM(c.was_abandoned)                AS abandoned_calls,
    SUM(c.was_resolved)                 AS resolved_calls,
    ROUND(AVG(c.handle_time_sec) FILTER (WHERE c.was_abandoned=0), 1) AS avg_aht_sec,
    ROUND(AVG(c.wait_time_sec)   FILTER (WHERE c.was_abandoned=0), 1) AS avg_wait_sec,
    ROUND(AVG(c.nps_score), 2)          AS avg_nps,
    SUM(c.transfer_count)               AS total_transfers
FROM fact_calls c
JOIN dim_agents a ON c.agent_id = a.agent_id
JOIN dim_queues q ON c.queue_id = q.queue_id
GROUP BY c.call_date, a.agent_id, a.first_name, a.last_name,
         a.team, a.level, q.queue_name;


-- ── VIEW: v_monthly_kpis ──────────────────────────────────────────────────
CREATE VIEW IF NOT EXISTS v_monthly_kpis AS
SELECT
    SUBSTR(call_date, 1, 7)                     AS month,
    COUNT(*)                                    AS total_calls,
    ROUND(SUM(was_abandoned)*100.0/COUNT(*),2)  AS abandon_rate_pct,
    ROUND(SUM(was_resolved)*100.0/
          NULLIF(COUNT(*) FILTER(WHERE was_abandoned=0),0),2) AS fcr_rate_pct,
    ROUND(AVG(handle_time_sec) FILTER(WHERE was_abandoned=0),1) AS avg_aht_sec,
    ROUND(AVG(wait_time_sec)   FILTER(WHERE was_abandoned=0),1) AS avg_wait_sec,
    ROUND(AVG(nps_score), 2)                    AS avg_nps,
    COUNT(DISTINCT agent_id)                    AS active_agents
FROM fact_calls
GROUP BY SUBSTR(call_date, 1, 7);


-- ============================================================
-- T-SQL STORED PROCEDURES (SQL Server syntax)
-- Run these in SQL Server Management Studio (SSMS)
-- ============================================================

/*
-- Procedure 1: Get agent performance report for a date range
CREATE OR ALTER PROCEDURE usp_AgentPerformanceReport
    @StartDate  DATE,
    @EndDate    DATE,
    @TeamFilter VARCHAR(50) = NULL    -- optional team filter
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        a.first_name + ' ' + a.last_name       AS AgentName,
        a.team,
        a.level,
        COUNT(c.call_id)                        AS TotalCalls,
        ROUND(AVG(CAST(c.handle_time_sec AS FLOAT))
              FILTER (WHERE c.was_abandoned=0),0) AS AvgAHT,
        ROUND(SUM(c.was_resolved) * 100.0 /
              NULLIF(COUNT(CASE WHEN c.was_abandoned=0 THEN 1 END),0),1) AS FCR_Pct,
        ROUND(AVG(CAST(c.nps_score AS FLOAT)),2) AS AvgNPS,
        ROUND(SUM(c.was_abandoned)*100.0/COUNT(*),1)  AS AbandonPct
    FROM fact_calls c
    JOIN dim_agents a ON c.agent_id = a.agent_id
    WHERE c.call_date BETWEEN @StartDate AND @EndDate
      AND (@TeamFilter IS NULL OR a.team = @TeamFilter)
    GROUP BY a.agent_id, a.first_name, a.last_name, a.team, a.level
    ORDER BY FCR_Pct DESC;
END;

-- Usage:
-- EXEC usp_AgentPerformanceReport '2024-01-01', '2024-03-31';
-- EXEC usp_AgentPerformanceReport '2024-01-01', '2024-03-31', 'Team Alpha';


-- Procedure 2: Flag agents below performance threshold
CREATE OR ALTER PROCEDURE usp_FlagUnderperformers
    @MinFCR         FLOAT = 60.0,    -- minimum acceptable FCR %
    @MaxAHT         INT   = 400,     -- maximum acceptable AHT (seconds)
    @LookbackDays   INT   = 30
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @StartDate DATE = DATEADD(DAY, -@LookbackDays, GETDATE());

    SELECT
        a.first_name + ' ' + a.last_name   AS AgentName,
        a.team,
        a.level,
        ROUND(AVG(CAST(c.handle_time_sec AS FLOAT))
              FILTER(WHERE c.was_abandoned=0),0) AS AvgAHT,
        ROUND(SUM(c.was_resolved)*100.0/
              NULLIF(COUNT(CASE WHEN c.was_abandoned=0 THEN 1 END),0),1) AS FCR_Pct,
        CASE
            WHEN AVG(CAST(c.handle_time_sec AS FLOAT))
                 FILTER(WHERE c.was_abandoned=0) > @MaxAHT THEN 'AHT too high'
            WHEN SUM(c.was_resolved)*100.0/
                 NULLIF(COUNT(CASE WHEN c.was_abandoned=0 THEN 1 END),0) < @MinFCR
                 THEN 'FCR below target'
            ELSE 'Both metrics below target'
        END AS Flag
    FROM fact_calls c
    JOIN dim_agents a ON c.agent_id = a.agent_id
    WHERE c.call_date >= @StartDate
      AND c.was_abandoned = 0
    GROUP BY a.agent_id, a.first_name, a.last_name, a.team, a.level
    HAVING
        AVG(CAST(c.handle_time_sec AS FLOAT)) > @MaxAHT
        OR SUM(c.was_resolved)*100.0/
           NULLIF(COUNT(CASE WHEN c.was_abandoned=0 THEN 1 END),0) < @MinFCR
    ORDER BY FCR_Pct ASC;
END;

-- Usage: EXEC usp_FlagUnderperformers @MinFCR=65, @MaxAHT=350, @LookbackDays=30;
*/
