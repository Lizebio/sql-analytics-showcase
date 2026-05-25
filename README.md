# SQL Analytics Showcase — Contact Centre KPIs 📞

A collection of production-quality SQL queries demonstrating advanced analytics on a synthetic contact centre dataset — modelled on the operational data I worked with at Grupo Elo and Tel Contact Center.

**Stack:** SQL (SQLite / SQL Server T-SQL) · Python (data generation)

---

## Why this project

SQL is my strongest skill, but it's the hardest to demonstrate in a portfolio — you can't just share a `.pbix` file or a notebook. This repo is my answer to that: a realistic dataset, a documented schema, and progressively complex queries showing what I actually do in day-to-day MIS work.

---

## Dataset

**Synthetic data — 15 months of contact centre operations (Jan 2024 – Mar 2025)**

| Table | Rows | Description |
|---|---|---|
| `dim_agents` | 20 | Agent master — name, team, level, targets |
| `dim_queues` | 5 | Queue types: Sales, Support, Billing, Retention, Enquiries |
| `fact_calls` | ~40,000 | One row per call — the main fact table |

Key fields: `handle_time_sec`, `wait_time_sec`, `was_abandoned`, `was_resolved`, `nps_score`, `transfer_count`

Generate it yourself:
```bash
pip install numpy
python data/generate_data.py
# → data/callcentre.db
```

---

## Query Files

| File | Concepts | Business Question |
|---|---|---|
| `01_kpi_overview.sql` | Aggregation, FILTER, joins | What are our overall KPIs? SLA compliance? |
| `02_window_functions.sql` | RANK, LAG, moving averages, running totals | Who are the top agents? Is volume trending up? |
| `03_cte_advanced.sql` | Multi-step CTEs, composite scores, pivot, cohort | How do I build a composite efficiency score? |
| `04_stored_procedures.sql` | Views, T-SQL procedures, parameters | How do I package queries for Power BI / SSRS? |
| `05_optimisation.sql` | Index-friendly queries, anti-patterns, EXPLAIN | Why is my report slow and how do I fix it? |

---

## Running the Queries

```bash
# SQLite shell
sqlite3 data/callcentre.db

# Run a specific file
sqlite3 data/callcentre.db < queries/01_kpi_overview.sql

# Interactive
sqlite3 data/callcentre.db
sqlite> .headers on
sqlite> .mode column
sqlite> SELECT * FROM v_monthly_kpis;
```

---

## Key Metrics Explained

| KPI | Definition | Why it matters |
|---|---|---|
| **AHT** | Avg Handle Time — talk + wrap-up | Efficiency metric; too high = coaching need |
| **FCR** | First Contact Resolution — % resolved without callback | #1 customer satisfaction driver |
| **Abandon Rate** | % of calls hung up before agent answers | SLA and staffing indicator |
| **NPS** | Net Promoter Score — 1 to 10 | Customer loyalty signal |
| **SLA** | % answered within 20 seconds | Industry standard: 80% threshold |

---

## Highlights

**Window Functions (`02_window_functions.sql`)**
- `RANK()` and `DENSE_RANK()` for leaderboards partitioned by team
- `LAG()` for month-over-month comparison — no self-join needed
- `ROWS BETWEEN 6 PRECEDING AND CURRENT ROW` for 7-day rolling average

**Composite Efficiency Score (`03_cte_advanced.sql`)**  
Three-stage CTE: raw aggregation → min-max normalisation → weighted score. Each agent gets a 0-100 score combining FCR (40%), AHT (25%), NPS (25%), abandon rate (10%). This mirrors the type of composite KPI I built for management dashboards at Grupo Elo.

**Escalation Risk Flagging (`03_cte_advanced.sql`)**  
Scores each call on 5 risk factors and flags HIGH/MEDIUM/LOW — a priority callback list for the QA team.

**Optimisation Examples (`05_optimisation.sql`)**  
Before/after for: function-in-WHERE (blocks index), SELECT *, correlated subquery vs JOIN, NOT IN vs NOT EXISTS.

---

## Design Decision

**Why SQLite instead of SQL Server?**  
Portability — zero setup for anyone cloning the repo. The schema and all query logic is standard SQL. The stored procedures in `04_stored_procedures.sql` are written in T-SQL (SQL Server syntax) since that's my production stack, with a note explaining the difference. In a real job context I'd deploy to SQL Server and connect Power BI directly.

---

*Built by [Lizebio Junior](https://lizebio.github.io/Portfolio-Lizebio/) · Dublin, Ireland*
