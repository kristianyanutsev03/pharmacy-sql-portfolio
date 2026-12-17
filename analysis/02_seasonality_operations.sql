-- Seasonality and store operations

set search_path to pharmacy;
\pset footer off


\echo '\n-- 2.1 share of respiratory + antibiotics by month'
select extract(month from order_date)::int as m,
       to_char(min(order_date), 'Mon') as month,
       round(100 * sum(revenue) filter (where category_name in ('Respiratory system', 'Anti-infectives (systemic)'))
                 / sum(revenue), 1) as resp_abx_pct,
       repeat('#', (100 * sum(revenue) filter (where category_name in ('Respiratory system', 'Anti-infectives (systemic)'))
                        / sum(revenue))::int) as bar
from v_order_lines
group by 1
order by 1;


\echo '\n-- 2.2 summer effect: coast vs inland (avg orders per day)'
-- comparing Jul-Aug with Apr/May/Sep/Oct, winter left out because of the flu season peak
with daily as (
    select case when s.city in ('Varna', 'Burgas') then 'coast' else 'inland' end as location,
           (o.ordered_at at time zone 'Europe/Sofia')::date as day,
           count(*) as orders
    from orders o
    join stores s using (store_id)
    where s.opened_on < '2024-01-01'
    group by 1, 2
)
select location,
       round(avg(orders) filter (where extract(month from day) in (7, 8)), 1)          as jul_aug,
       round(avg(orders) filter (where extract(month from day) in (4, 5, 9, 10)), 1)   as spring_autumn,
       round(100 * (avg(orders) filter (where extract(month from day) in (7, 8))
                  / avg(orders) filter (where extract(month from day) in (4, 5, 9, 10)) - 1), 1) as uplift_pct
from daily
group by location;


\echo '\n-- 2.3 avg orders by weekday and time slot (all stores)'
with t as (
    select extract(isodow from ordered_at at time zone 'Europe/Sofia')::int as dow,
           (extract(hour from ordered_at at time zone 'Europe/Sofia')::int / 2) * 2 as slot,
           (ordered_at at time zone 'Europe/Sofia')::date as day
    from orders
), per_day as (
    select dow, slot, day, count(*) as n
    from t
    group by 1, 2, 3
)
select lpad(slot::text, 2, '0') || '-' || lpad((slot + 2)::text, 2, '0') as hours,
       round(avg(n) filter (where dow = 1), 1) as mon,
       round(avg(n) filter (where dow = 2), 1) as tue,
       round(avg(n) filter (where dow = 3), 1) as wed,
       round(avg(n) filter (where dow = 4), 1) as thu,
       round(avg(n) filter (where dow = 5), 1) as fri,
       round(avg(n) filter (where dow = 6), 1) as sat,
       round(avg(n) filter (where dow = 7), 1) as sun
from per_day
group by slot
order by slot;


\echo '\n-- 2.4 new stores: revenue by month since opening vs mature store of same type'
with new_store as (
    select s.store_name, s.store_type,
           (extract(year from age(date_trunc('month', l.order_date), date_trunc('month', s.opened_on))) * 12
          + extract(month from age(date_trunc('month', l.order_date), date_trunc('month', s.opened_on))))::int as month_no,
           sum(l.revenue) as revenue
    from v_order_lines l
    join stores s using (store_id)
    where s.opened_on >= '2024-01-01'
    group by 1, 2, 3
), mature as (
    -- avg monthly revenue in 2025 of stores opened before 2024
    select s.store_type, avg(k.revenue) as avg_month_rev
    from mv_store_monthly_kpis k
    join stores s using (store_id)
    where s.opened_on < '2024-01-01' and k.month >= '2025-01-01'
    group by 1
)
select n.store_name, n.month_no, n.revenue,
       round(100 * n.revenue / m.avg_month_rev) as pct_of_mature
from new_store n
join mature m using (store_type)
where n.month_no in (0, 1, 2, 3, 6, 9, 12, 18)
order by 1, 2;


\echo '\n-- 2.5 stock that runs out before the supplier can deliver'
-- demand = avg units/day over the last 90 days
with demand as (
    select store_id, product_id, sum(quantity) / 90.0 as units_per_day
    from v_order_lines
    where order_date > date '2025-12-31' - 90
    group by 1, 2
)
select s.store_name, p.product_name, i.qty_on_hand, i.reorder_level,
       round(coalesce(d.units_per_day, 0), 2)            as units_per_day,
       round(i.qty_on_hand / nullif(d.units_per_day, 0), 1) as days_left,
       sup.supplier_name, sup.lead_time_days
from inventory i
join stores s using (store_id)
join products p using (product_id)
join suppliers sup using (supplier_id)
left join demand d using (store_id, product_id)
where i.qty_on_hand < i.reorder_level
  and i.qty_on_hand / nullif(d.units_per_day, 0) < sup.lead_time_days + 3   -- +3 days buffer
order by days_left
limit 15;
