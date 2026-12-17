-- =====================================================================
-- 04_analysis.sql  —  15 business questions, each answered with one query
-- Data period: 2024-01-01 .. 2025-12-31. Amounts in EUR.
-- =====================================================================
SET search_path TO pharmacy;
\pset footer off

-- =====================================================================
-- SECTION A. SALES PERFORMANCE
-- =====================================================================

\echo '\n=== Q1. Monthly revenue, gross margin and month-over-month growth ==='
-- Techniques: CTE, date_trunc, LAG window function, NULLIF for safe division
WITH monthly AS (
    SELECT date_trunc('month', order_date)::date AS month,
           sum(revenue)                          AS revenue,
           sum(gross_profit)                     AS gross_profit
    FROM v_order_lines
    GROUP BY 1
)
SELECT to_char(month, 'YYYY-MM')                                          AS month,
       revenue,
       round(100 * gross_profit / revenue, 1)                             AS gross_margin_pct,
       round(100 * (revenue / NULLIF(lag(revenue) OVER (ORDER BY month), 0) - 1), 1) AS mom_growth_pct
FROM monthly
ORDER BY month;

\echo '\n=== Q2. Year-over-year growth per store, ranked (like-for-like stores only) ==='
-- Techniques: conditional aggregation with FILTER, RANK, HAVING
SELECT store_name,
       sum(revenue) FILTER (WHERE order_date <  '2025-01-01') AS revenue_2024,
       sum(revenue) FILTER (WHERE order_date >= '2025-01-01') AS revenue_2025,
       round(100 * (sum(revenue) FILTER (WHERE order_date >= '2025-01-01')
                  / sum(revenue) FILTER (WHERE order_date <  '2025-01-01') - 1), 1) AS yoy_growth_pct,
       rank() OVER (ORDER BY sum(revenue) FILTER (WHERE order_date >= '2025-01-01')
                           / sum(revenue) FILTER (WHERE order_date <  '2025-01-01') DESC) AS growth_rank
FROM v_order_lines
WHERE store_id IN (SELECT store_id FROM stores WHERE opened_on < '2024-01-01')  -- like-for-like
GROUP BY store_name
ORDER BY growth_rank;

\echo '\n=== Q3. Top 3 products in every category by 2025 revenue ==='
-- Techniques: DENSE_RANK partitioned by category, share of category total
WITH product_rev AS (
    SELECT category_name, product_name, sum(revenue) AS revenue
    FROM v_order_lines
    WHERE order_date >= '2025-01-01'
    GROUP BY category_name, product_name
), ranked AS (
    SELECT *,
           dense_rank() OVER (PARTITION BY category_name ORDER BY revenue DESC) AS rnk,
           round(100 * revenue / sum(revenue) OVER (PARTITION BY category_name), 1) AS pct_of_category
    FROM product_rev
)
SELECT category_name, rnk, product_name, revenue, pct_of_category
FROM ranked
WHERE rnk <= 3
ORDER BY category_name, rnk;

\echo '\n=== Q4. ABC (Pareto) classification of products ==='
-- Techniques: running total with SUM() OVER (ORDER BY ...), CASE bands
WITH product_rev AS (
    SELECT product_name, sum(revenue) AS revenue
    FROM v_order_lines GROUP BY product_name
), cumulative AS (
    SELECT product_name, revenue,
           round(100 * sum(revenue) OVER (ORDER BY revenue DESC ROWS UNBOUNDED PRECEDING)
                     / sum(revenue) OVER (), 1) AS cum_pct
    FROM product_rev
)
SELECT CASE WHEN cum_pct <= 80 THEN 'A (top 80 %)'
            WHEN cum_pct <= 95 THEN 'B (next 15 %)'
            ELSE 'C (last 5 %)' END                  AS abc_class,
       count(*)                                      AS products,
       sum(revenue)                                  AS revenue,
       string_agg(product_name, ', ' ORDER BY revenue DESC) FILTER (WHERE cum_pct <= 40) AS top_sellers
FROM cumulative
GROUP BY 1
ORDER BY 1;

-- =====================================================================
-- SECTION B. SEASONALITY & OPERATIONS
-- =====================================================================

\echo '\n=== Q5. Seasonality: share of respiratory & anti-infective sales by month ==='
-- Techniques: EXTRACT, ratio of filtered aggregates, text bar chart with repeat()
SELECT extract(month FROM order_date)::int                                  AS month_no,
       to_char(min(order_date), 'Mon')                                     AS month,
       round(100 * sum(revenue) FILTER (WHERE category_name IN ('Respiratory system',
                                                                'Anti-infectives (systemic)'))
                 / sum(revenue), 1)                                        AS resp_infect_share_pct,
       repeat('#', (100 * sum(revenue) FILTER (WHERE category_name IN ('Respiratory system',
                                         'Anti-infectives (systemic)')) / sum(revenue))::int) AS bar
FROM v_order_lines
GROUP BY 1
ORDER BY 1;

\echo '\n=== Q6. Tourist effect: summer vs rest-of-year average daily orders, coast vs inland ==='
-- Techniques: two-level aggregation, CASE grouping, ratio between groups
WITH daily AS (
    SELECT CASE WHEN s.city IN ('Varna', 'Burgas') THEN 'Coastal' ELSE 'Inland' END AS location,
           (o.ordered_at AT TIME ZONE 'Europe/Sofia')::date AS day,
           count(*) AS orders
    FROM orders o JOIN stores s USING (store_id)
    WHERE s.opened_on < '2024-01-01'
    GROUP BY 1, 2
)
SELECT location,
       round(avg(orders) FILTER (WHERE extract(month FROM day) IN (7, 8)), 1)     AS avg_daily_orders_jul_aug,
       round(avg(orders) FILTER (WHERE extract(month FROM day) IN (4, 5, 9, 10)), 1) AS avg_daily_orders_spring_autumn,
       round(100 * (avg(orders) FILTER (WHERE extract(month FROM day) IN (7, 8))
                  / avg(orders) FILTER (WHERE extract(month FROM day) IN (4, 5, 9, 10)) - 1), 1) AS summer_uplift_pct
FROM daily
GROUP BY location;

\echo '\n=== Q7. Staffing heatmap: average orders per weekday x 2-hour slot ==='
-- Techniques: crosstab-style pivot using FILTER, local time zone conversion
WITH slots AS (
    SELECT extract(isodow FROM ordered_at AT TIME ZONE 'Europe/Sofia')::int        AS dow,
           (extract(hour FROM ordered_at AT TIME ZONE 'Europe/Sofia')::int / 2) * 2 AS slot,
           (ordered_at AT TIME ZONE 'Europe/Sofia')::date                           AS day
    FROM orders
), per_day AS (
    SELECT dow, slot, day, count(*) AS n FROM slots GROUP BY 1, 2, 3
)
SELECT slot || ':00-' || (slot + 2) || ':00' AS time_slot,
       round(avg(n) FILTER (WHERE dow = 1), 1) AS mon,
       round(avg(n) FILTER (WHERE dow = 2), 1) AS tue,
       round(avg(n) FILTER (WHERE dow = 3), 1) AS wed,
       round(avg(n) FILTER (WHERE dow = 4), 1) AS thu,
       round(avg(n) FILTER (WHERE dow = 5), 1) AS fri,
       round(avg(n) FILTER (WHERE dow = 6), 1) AS sat,
       round(avg(n) FILTER (WHERE dow = 7), 1) AS sun
FROM per_day
GROUP BY slot
ORDER BY slot;

\echo '\n=== Q8. New-store ramp-up: revenue by months since opening ==='
-- Techniques: AGE() / date arithmetic, comparison against mature-store benchmark
WITH new_store_months AS (
    SELECT s.store_name, s.store_type,
           (extract(year FROM age(date_trunc('month', l.order_date), date_trunc('month', s.opened_on))) * 12
          + extract(month FROM age(date_trunc('month', l.order_date), date_trunc('month', s.opened_on))))::int
               AS months_open,
           sum(l.revenue) AS revenue
    FROM v_order_lines l JOIN stores s USING (store_id)
    WHERE s.opened_on >= '2024-01-01'
    GROUP BY 1, 2, 3
), benchmark AS (   -- average monthly revenue of mature stores of the same type in 2025
    SELECT s.store_type, avg(k.revenue) AS mature_monthly_revenue
    FROM mv_store_monthly_kpis k JOIN stores s USING (store_id)
    WHERE s.opened_on < '2024-01-01' AND k.month >= '2025-01-01'
    GROUP BY s.store_type
)
SELECT n.store_name, n.months_open, n.revenue,
       round(100 * n.revenue / b.mature_monthly_revenue) AS pct_of_mature_store
FROM new_store_months n JOIN benchmark b USING (store_type)
WHERE n.months_open IN (0, 1, 2, 3, 6, 9, 12, 18)
ORDER BY n.store_name, n.months_open;

\echo '\n=== Q9. Inventory risk: products below reorder level and days of stock left ==='
-- Techniques: LEFT JOIN to recent demand, COALESCE, NULLIF, ordering by urgency
WITH demand AS (
    SELECT store_id, product_id, sum(quantity) / 90.0 AS avg_daily_units
    FROM v_order_lines
    WHERE order_date > date '2025-12-31' - 90
    GROUP BY store_id, product_id
)
SELECT s.store_name, p.product_name, i.qty_on_hand, i.reorder_level,
       round(coalesce(d.avg_daily_units, 0), 2)                    AS avg_daily_units,
       round(i.qty_on_hand / NULLIF(d.avg_daily_units, 0), 1)      AS days_of_stock,
       sup.supplier_name, sup.lead_time_days
FROM inventory i
JOIN stores    s   USING (store_id)
JOIN products  p   USING (product_id)
JOIN suppliers sup USING (supplier_id)
LEFT JOIN demand d USING (store_id, product_id)
WHERE i.qty_on_hand < i.reorder_level
  AND i.qty_on_hand / NULLIF(d.avg_daily_units, 0) < sup.lead_time_days + 3   -- will run out before delivery
ORDER BY days_of_stock
LIMIT 15;

-- =====================================================================
-- SECTION C. CUSTOMERS
-- =====================================================================

\echo '\n=== Q10. RFM segmentation of identified customers ==='
-- Techniques: NTILE scoring, CASE-based segment rules, segment summary
WITH rfm AS (
    SELECT customer_id,
           date '2025-12-31' - max(order_date)  AS recency_days,
           count(DISTINCT order_id)              AS frequency,
           sum(revenue)                          AS monetary
    FROM v_order_lines
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id
), scored AS (
    SELECT *,
           ntile(5) OVER (ORDER BY recency_days DESC) AS r,   -- 5 = most recent
           ntile(5) OVER (ORDER BY frequency)         AS f,
           ntile(5) OVER (ORDER BY monetary)          AS m
    FROM rfm
)
SELECT CASE WHEN r >= 4 AND f >= 4               THEN '1 Champions'
            WHEN r >= 3 AND f >= 3               THEN '2 Loyal'
            WHEN r >= 4 AND f <= 2               THEN '3 New / promising'
            WHEN r <= 2 AND f >= 3               THEN '4 At risk'
            ELSE                                      '5 Hibernating' END AS segment,
       count(*)                                    AS customers,
       round(avg(recency_days))                    AS avg_recency_days,
       round(avg(frequency), 1)                    AS avg_orders,
       round(avg(monetary), 2)                     AS avg_spend,
       round(100 * sum(monetary) / sum(sum(monetary)) OVER (), 1) AS pct_of_customer_revenue
FROM scored
GROUP BY 1
ORDER BY 1;

\echo '\n=== Q11. Quarterly cohort retention (cohort = quarter of first purchase) ==='
-- Techniques: cohort CTE, MIN() OVER, quarter offsets, retention matrix pivot
WITH activity AS (
    SELECT DISTINCT customer_id, date_trunc('quarter', order_date)::date AS qtr
    FROM v_order_lines WHERE customer_id IS NOT NULL
), cohorts AS (
    SELECT customer_id, qtr,
           min(qtr) OVER (PARTITION BY customer_id) AS cohort
    FROM activity
), offsets AS (
    SELECT cohort,
           ((extract(year FROM qtr) - extract(year FROM cohort)) * 4
            + extract(quarter FROM qtr) - extract(quarter FROM cohort))::int AS q_offset,
           count(*) AS active
    FROM cohorts GROUP BY 1, 2
)
SELECT to_char(cohort, 'YYYY-"Q"Q')                                   AS cohort,
       max(active) FILTER (WHERE q_offset = 0)                        AS size,
       round(100.0 * max(active) FILTER (WHERE q_offset = 1) / max(active) FILTER (WHERE q_offset = 0)) AS q1_pct,
       round(100.0 * max(active) FILTER (WHERE q_offset = 2) / max(active) FILTER (WHERE q_offset = 0)) AS q2_pct,
       round(100.0 * max(active) FILTER (WHERE q_offset = 3) / max(active) FILTER (WHERE q_offset = 0)) AS q3_pct,
       round(100.0 * max(active) FILTER (WHERE q_offset = 4) / max(active) FILTER (WHERE q_offset = 0)) AS q4_pct
FROM offsets
GROUP BY cohort
ORDER BY cohort;

\echo '\n=== Q12. Do loyalty members spend more per visit than anonymous shoppers? ==='
-- Techniques: LEFT JOIN with COALESCE label, percentile_cont (median)
WITH baskets AS (
    SELECT o.order_id,
           coalesce(c.loyalty_tier, 'anonymous')  AS shopper_type,
           sum(l.revenue)                         AS basket_value,
           count(*)                               AS items
    FROM orders o
    JOIN v_order_lines l USING (order_id)
    LEFT JOIN customers c ON c.customer_id = o.customer_id
    WHERE NOT l.is_rx_order               -- compare OTC-only visits like for like
    GROUP BY o.order_id, c.loyalty_tier
)
SELECT shopper_type,
       count(*)                                                        AS orders,
       round(avg(basket_value), 2)                                     AS avg_basket,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY basket_value)::numeric, 2) AS median_basket,
       round(avg(items), 2)                                            AS avg_lines
FROM baskets
GROUP BY shopper_type
ORDER BY avg_basket DESC;

-- =====================================================================
-- SECTION D. PHARMACY-SPECIFIC
-- =====================================================================

\echo '\n=== Q13. Medication adherence: Proportion of Days Covered (PDC) for chronic therapies ==='
-- PDC = distinct days with medication on hand / days in the follow-up period.
-- PDC >= 80 % is the standard threshold for "adherent".
-- Techniques: generate_series to expand each fill into covered days,
-- DISTINCT to handle overlapping fills, LEAST to cap at period end.
WITH fills AS (
    SELECT l.customer_id, l.product_id, l.product_name, l.order_date,
           p.pack_days * l.quantity AS days_supply
    FROM v_order_lines l JOIN products p USING (product_id)
    WHERE p.pack_days IS NOT NULL AND l.customer_id IS NOT NULL
), patients AS (
    SELECT customer_id, product_id, product_name,
           min(order_date) AS first_fill, count(*) AS fills
    FROM fills GROUP BY 1, 2, 3
    HAVING count(*) >= 3 AND min(order_date) <= date '2025-12-31' - 180  -- at least 6 months follow-up
), covered AS (
    SELECT f.customer_id, f.product_id, count(DISTINCT d) AS days_covered
    FROM fills f
    JOIN patients pt USING (customer_id, product_id)
    CROSS JOIN LATERAL generate_series(f.order_date,
                                       least(f.order_date + f.days_supply - 1, date '2025-12-31'),
                                       interval '1 day') AS d
    GROUP BY 1, 2
), pdc AS (
    SELECT pt.product_name,
           round(c.days_covered::numeric / (date '2025-12-31' - pt.first_fill + 1), 3) AS pdc
    FROM patients pt JOIN covered c USING (customer_id, product_id)
)
SELECT product_name,
       count(*)                                            AS patients,
       round(100 * avg(pdc), 1)                            AS avg_pdc_pct,
       round(100.0 * count(*) FILTER (WHERE pdc >= 0.8) / count(*), 1) AS pct_adherent,
       count(*) FILTER (WHERE pdc < 0.8)                   AS patients_to_follow_up
FROM pdc
GROUP BY ROLLUP (product_name)
ORDER BY product_name NULLS LAST;

\echo '\n=== Q14. Prescriber analysis: Rx revenue and therapy mix by doctor specialty ==='
-- Techniques: multi-table join, mode() ordered-set aggregate, share of total
SELECT d.specialty,
       count(DISTINCT d.doctor_id)                        AS doctors,
       count(DISTINCT pr.prescription_id)                 AS prescriptions,
       sum(l.revenue) FILTER (WHERE l.is_prescription)    AS rx_revenue,
       round(100 * sum(l.revenue) FILTER (WHERE l.is_prescription)
                 / sum(sum(l.revenue) FILTER (WHERE l.is_prescription)) OVER (), 1) AS pct_of_rx_revenue,
       mode() WITHIN GROUP (ORDER BY l.category_name) FILTER (WHERE l.is_prescription) AS most_common_category
FROM prescriptions pr
JOIN doctors d       USING (doctor_id)
JOIN orders  o       ON o.prescription_id = pr.prescription_id
JOIN v_order_lines l ON l.order_id = o.order_id
GROUP BY d.specialty
ORDER BY rx_revenue DESC;

\echo '\n=== Q15. Market basket: product pairs most often bought together (support & lift) ==='
-- lift > 1 means the pair occurs more often than if purchases were independent.
-- Techniques: self-join on order with a < b to avoid duplicates, probability maths
WITH lines AS (
    SELECT order_id, product_name FROM v_order_lines
), totals AS (
    SELECT count(DISTINCT order_id)::numeric AS n_orders FROM lines
), product_freq AS (
    SELECT product_name, count(*) AS n FROM lines GROUP BY product_name
), pairs AS (
    SELECT a.product_name AS product_a, b.product_name AS product_b, count(*) AS n_together
    FROM lines a
    JOIN lines b ON a.order_id = b.order_id AND a.product_name < b.product_name
    GROUP BY 1, 2
    HAVING count(*) >= 50                    -- minimum support, ignore rare pairs
)
SELECT p.product_a, p.product_b, p.n_together,
       round(100 * p.n_together / t.n_orders, 2)                            AS support_pct,
       round(p.n_together * t.n_orders / (fa.n * fb.n), 2)                 AS lift
FROM pairs p
CROSS JOIN totals t
JOIN product_freq fa ON fa.product_name = p.product_a
JOIN product_freq fb ON fb.product_name = p.product_b
ORDER BY lift DESC
LIMIT 10;

\echo '\n=== Bonus. Did the 4 % price rise in 2025 hurt volume? (units, price, revenue by category) ==='
-- Techniques: FILTER, percentage change, separating price vs volume effect
SELECT category_name,
       sum(quantity) FILTER (WHERE order_date <  '2025-01-01')            AS units_2024,
       sum(quantity) FILTER (WHERE order_date >= '2025-01-01')            AS units_2025,
       round(100 * (sum(quantity) FILTER (WHERE order_date >= '2025-01-01')::numeric
                  / sum(quantity) FILTER (WHERE order_date <  '2025-01-01') - 1), 1) AS volume_change_pct,
       round(100 * (sum(revenue) FILTER (WHERE order_date >= '2025-01-01')
                  / sum(revenue) FILTER (WHERE order_date <  '2025-01-01') - 1), 1)  AS revenue_change_pct
FROM v_order_lines
WHERE store_id IN (SELECT store_id FROM stores WHERE opened_on < '2024-01-01')
GROUP BY category_name
ORDER BY volume_change_pct DESC;
