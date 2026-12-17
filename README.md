# PharmaChain Analytics — a PostgreSQL portfolio project

An end-to-end SQL project for a fictional pharmacy chain: **12 stores in 6 Bulgarian cities**, two years of
sales (2024–2025), **70 000 orders, 119 000 order lines, 14 000 prescriptions and 3 000 loyalty customers**.

I designed the database, generated realistic data in pure SQL, enforced pharmacy business rules with
constraints and triggers, wrote automated tests, and answered **15 business questions** that a pharmacy
chain's commercial, operations and pharmacy teams would ask.

> All data is synthetic and generated reproducibly (`setseed`), so every number below can be checked by
> re-running the scripts. Company, store and supplier names are fictional.

---

## Quick start

Requires PostgreSQL 14 or later (tested on PostgreSQL 19).

```bash
createdb pharmacy_portfolio
```

```bash
psql -d pharmacy_portfolio -f run_all.sql
```

The full build — schema, data, objects, tests and all analysis queries — takes about 10 seconds.
Run a single file afterwards with, for example, `psql -d pharmacy_portfolio -f sql/04_analysis.sql`.

## Project structure

| File | What it does |
|---|---|
| [`sql/01_schema.sql`](sql/01_schema.sql) | 3NF schema: 12 tables, primary/foreign keys, `CHECK`/`UNIQUE` constraints, identity columns, indexes |
| [`sql/02_seed.sql`](sql/02_seed.sql) | Generates all data in SQL with `generate_series`, weighted random sampling and seasonality |
| [`sql/03_objects.sql`](sql/03_objects.sql) | Views, a materialized view, a function, a stored procedure and three triggers |
| [`sql/04_analysis.sql`](sql/04_analysis.sql) | 15 business questions + 1 bonus, each solved and commented |
| [`sql/05_tests.sql`](sql/05_tests.sql) | 14 automated data-quality and business-rule tests, run in a rolled-back transaction |
| [`results/analysis_results.txt`](results/analysis_results.txt) | Output of every analysis query |
| [`results/test_results.txt`](results/test_results.txt) | Test run output |

## Data model

```mermaid
erDiagram
    regions     ||--o{ stores        : contains
    stores      ||--o{ orders        : takes
    stores      ||--o{ inventory     : stocks
    customers   ||--o{ orders        : places
    customers   ||--o{ prescriptions : receives
    doctors     ||--o{ prescriptions : writes
    prescriptions |o--o| orders      : "filled by"
    orders      ||--|{ order_items   : contains
    products    ||--o{ order_items   : "sold as"
    products    ||--o{ inventory     : "held as"
    categories  ||--o{ products      : groups
    suppliers   ||--o{ products      : supplies
    products    ||--o{ price_change_log : audits
```

Design choices:

- **Categories follow the WHO ATC classification** (level 1), with supplements as a separate, non-ATC group.
- **`orders.customer_id` is nullable**: about 40 % of shoppers are anonymous walk-ins, as in a real pharmacy.
- **`orders.prescription_id` is `UNIQUE`**: a prescription can be filled only once.
- **`products.pack_days`** stores days of therapy per pack for chronic medicines; it drives the adherence analysis.
- **Timestamps are `timestamptz`** and converted to `Europe/Sofia` for reporting, so daylight-saving changes are handled correctly.
- **Foreign keys are indexed explicitly**, because PostgreSQL does not do it automatically.

## Business rules enforced in the database

| Rule | How |
|---|---|
| A prescription-only medicine needs a prescription valid on the day of sale | `BEFORE INSERT` trigger `trg_check_prescription` |
| A sale decrements store stock; you cannot sell what you do not have | `AFTER INSERT` trigger `trg_decrement_inventory` |
| Every list-price change is audited (who, when, old/new) | `AFTER UPDATE` trigger writing to `price_change_log` |
| Shelf price can never be below cost | `CHECK (list_price >= unit_cost)` |
| Loyalty tier = trailing-12-month spend (gold ≥ €250, silver ≥ €100) | procedure `sp_refresh_loyalty_tiers()` |

All of these are covered by [`sql/05_tests.sql`](sql/05_tests.sql).

## Business questions and key findings

| # | Question | Main SQL techniques | Finding |
|---|---|---|---|
| Q1 | How do revenue and margin develop month by month? | CTE, `LAG`, `NULLIF` | €986k revenue over 2 years. Gross margin went up from 41.8 % to 44.2 % in Jan 2025, when prices rose 4 %. December is the peak month both years. |
| Q2 | Which mature stores grew fastest year on year? | `FILTER`, `RANK` | All 10 like-for-like stores grew. Ruse (+14.9 %) and Varna Center (+13.1 %) led; the Sofia and Plovdiv flagships grew only 4–5 %. |
| Q3 | Top 3 products per category? | `DENSE_RANK` partitioned, share of category | Probiotic complex is the #1 supplement (29 % of its category), mainly because it is sold together with antibiotics (see Q15). |
| Q4 | Which products make most of the money (ABC)? | running `SUM() OVER` | 19 of 36 products (53 %) bring 80 % of revenue. The 8 "C" products are candidates for range review. |
| Q5 | How seasonal is demand? | `EXTRACT`, text bar chart | Respiratory and anti-infective products are 45 % of sales in Dec–Jan but only 14 % in Jun–Aug: winter stock planning matters. |
| Q6 | Do coastal stores have a tourist season? | two-level aggregation | Yes: Varna and Burgas take 30 % more orders per day in Jul–Aug; inland stores take 9 % fewer. |
| Q7 | When do we need staff? | pivot with `FILTER` | Weekday traffic is flat from 08:00 to 20:00; Sunday is about 35 % lower and the last two hours are about half as busy. |
| Q8 | How fast do new stores ramp up? | `AGE()`, benchmark CTE | New stores reach about 50 % of a mature store's revenue by month 3 and 80–95 % by month 6. |
| Q9 | Which products will run out before the supplier delivers? | `LEFT JOIN` demand, days of cover vs lead time | 10 store–product combinations need urgent reorder, 4 of them already out of stock (including a salbutamol inhaler). |
| Q10 | Who are our best customers (RFM)? | `NTILE` scoring | "Champions" are 24 % of members but bring 52 % of member revenue; 481 "at risk" customers (avg €216 spend) are a win-back target. |
| Q11 | Do new members keep coming back? | cohort analysis, retention matrix | 62–74 % of each new cohort is active again in the next quarter. Older cohorts are more loyal. |
| Q12 | Do loyalty members spend more per visit? | `percentile_cont` (median) | Only a little: €14.00 average basket for silver members vs €13.52 for anonymous shoppers. The loyalty value is in **visit frequency**, not basket size. |
| Q13 | Do chronic patients take their medicine regularly? | **Proportion of Days Covered** with `generate_series` + `DISTINCT` | Average PDC is 74 %; **only 56 % of patients are adherent (PDC ≥ 80 %)**. 196 patients can be flagged for a pharmacist follow-up call. |
| Q14 | Which prescribers drive Rx revenue? | multi-join, `mode()` | GPs write 63 % of prescriptions and bring 60 % of Rx revenue, mostly antibiotics; pulmonologists come second. |
| Q15 | Which products are bought together? | self-join, support and **lift** | Antibiotic + probiotic has a **lift of about 7**, the strongest pairing. Supports a "probiotic with every antibiotic" counter prompt. |
| Bonus | Did the 4 % price rise in 2025 reduce volume? | price vs volume split | No: volume held or grew in 7 of 9 categories; dermatologicals fell slightly (−2.3 %). Cardiovascular volume grew 31 % as the chronic-patient base grew. |

The full query output is in [`results/analysis_results.txt`](results/analysis_results.txt).

## SQL skills demonstrated

- **Modelling**: normalisation, surrogate keys, PK/FK, `CHECK`, `UNIQUE`, nullable foreign keys, partial indexes
- **Querying**: multi-table `JOIN`s, `LEFT JOIN`, self-joins, subqueries, correlated `LATERAL` joins, CTEs
- **Window functions**: `LAG`, `RANK`, `DENSE_RANK`, `NTILE`, `MIN() OVER`, running totals with frame clauses
- **Aggregation**: `FILTER`, `ROLLUP`, `percentile_cont`, `mode()`, `string_agg`, conditional pivots
- **Dates and times**: `date_trunc`, `AGE`, `generate_series` over dates, time zones and daylight saving
- **Database programming**: views, materialized views with a unique index for `REFRESH ... CONCURRENTLY`,
  SQL and PL/pgSQL functions, procedures, triggers, custom errors with `SQLSTATE`, pinned `search_path`
- **Data engineering**: reproducible synthetic data, weighted sampling without replacement
  (Efraimidis–Spirakis), bulk loading before creating triggers, sequence resets
- **Quality**: automated tests for data integrity and every business rule, run in a rolled-back transaction

## Possible extensions

- Connect Power BI, Tableau or Metabase to `mv_store_monthly_kpis` for a dashboard
- Add `EXPLAIN ANALYZE` benchmarks before and after the indexes
- Partition `orders` by month as the data grows
- Row-level security so store managers see only their own store
