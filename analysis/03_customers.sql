-- Loyalty customers
-- note: ~36% of orders are anonymous, everything here is only about card holders

set search_path to pharmacy;
\pset footer off


\echo '\n-- 3.1 RFM segments'
-- scores 1-5 with ntile, 5 = best. segment rules are my own simplification
-- customer_id as tie-breaker, otherwise customers with equal values can land in a different
-- bucket from run to run
with rfm as (
    select customer_id,
           date '2025-12-31' - max(order_date) as recency_days,
           count(distinct order_id)            as frequency,
           sum(revenue)                        as monetary
    from v_order_lines
    where customer_id is not null
    group by 1
), scored as (
    select *,
           ntile(5) over (order by recency_days desc, customer_id) as r,
           ntile(5) over (order by frequency, customer_id)         as f,
           ntile(5) over (order by monetary, customer_id)          as m
    from rfm
)
select case when r >= 4 and f >= 4 then '1 champions'
            when r >= 3 and f >= 3 then '2 loyal'
            when r >= 4 and f <= 2 then '3 new'
            when r <= 2 and f >= 3 then '4 at risk'
            else '5 hibernating' end as segment,
       count(*)                     as customers,
       round(avg(recency_days))     as avg_recency,
       round(avg(frequency), 1)     as avg_orders,
       round(avg(monetary), 2)      as avg_spend,
       round(100 * sum(monetary) / sum(sum(monetary)) over (), 1) as pct_revenue
from scored
group by 1
order by 1;


\echo '\n-- 3.2 quarterly retention by first-purchase cohort'
-- 2024-Q1 cohort is mostly existing members (data starts in 2024), so it looks better than the rest
with activity as (
    select distinct customer_id, date_trunc('quarter', order_date)::date as qtr
    from v_order_lines
    where customer_id is not null
), c as (
    select customer_id, qtr, min(qtr) over (partition by customer_id) as cohort
    from activity
), counts as (
    select cohort,
           ((extract(year from qtr) - extract(year from cohort)) * 4
             + extract(quarter from qtr) - extract(quarter from cohort))::int as q,
           count(*) as active
    from c
    group by 1, 2
)
select to_char(cohort, 'YYYY-"Q"Q') as cohort,
       max(active) filter (where q = 0) as size,
       round(100.0 * max(active) filter (where q = 1) / max(active) filter (where q = 0)) as q1,
       round(100.0 * max(active) filter (where q = 2) / max(active) filter (where q = 0)) as q2,
       round(100.0 * max(active) filter (where q = 3) / max(active) filter (where q = 0)) as q3,
       round(100.0 * max(active) filter (where q = 4) / max(active) filter (where q = 0)) as q4
from counts
group by cohort
order by cohort;


\echo '\n-- 3.3 basket size: loyalty tiers vs anonymous'
-- OTC-only visits, prescription orders would skew it
with baskets as (
    select o.order_id,
           coalesce(c.loyalty_tier, 'anonymous') as shopper,
           sum(l.revenue) as basket,
           count(*)       as lines
    from orders o
    join v_order_lines l using (order_id)
    left join customers c on c.customer_id = o.customer_id
    where not l.is_rx_order
    group by o.order_id, c.loyalty_tier
)
select coalesce(shopper, 'all members') as shopper,
       count(*)                as orders,
       round(avg(basket), 2)   as avg_basket,
       round(percentile_cont(0.5) within group (order by basket)::numeric, 2) as median_basket,
       round(avg(lines), 2)    as avg_lines
from baskets
-- one row per tier + one extra row for all card holders together
group by grouping sets ((shopper), (shopper <> 'anonymous'))
having shopper is not null or bool_and(shopper <> 'anonymous')
order by avg_basket desc;
