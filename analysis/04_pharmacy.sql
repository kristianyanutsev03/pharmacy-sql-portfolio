-- Pharmacy-specific questions: adherence, prescribers, cross-selling, pricing

set search_path to pharmacy;
\pset footer off


\echo '\n-- 4.1 adherence (PDC) for chronic medicines'
-- PDC = days with medicine on hand / days since first fill (until 31 Dec 2025)
-- >= 80% counts as adherent (usual cut-off in adherence studies)
-- each fill is expanded to the days it covers, count(distinct) so overlapping refills aren't double counted
-- only patients with 3+ fills and at least 6 months of follow-up
with fills as (
    select l.customer_id, l.product_id, l.product_name, l.order_date,
           p.pack_days * l.quantity as days_supply
    from v_order_lines l
    join products p using (product_id)
    where p.pack_days is not null
      and l.customer_id is not null
), patients as (
    select customer_id, product_id, product_name, min(order_date) as first_fill
    from fills
    group by 1, 2, 3
    having count(*) >= 3
       and min(order_date) <= date '2025-12-31' - 180
), covered as (
    select f.customer_id, f.product_id, count(distinct d) as days_covered
    from fills f
    join patients pt using (customer_id, product_id)
    cross join lateral generate_series(f.order_date,
                                       least(f.order_date + f.days_supply - 1, date '2025-12-31'),
                                       interval '1 day') d
    group by 1, 2
), pdc as (
    select pt.product_name,
           round(c.days_covered::numeric / (date '2025-12-31' - pt.first_fill + 1), 3) as pdc
    from patients pt
    join covered c using (customer_id, product_id)
)
select coalesce(product_name, 'TOTAL') as product,
       count(*) as patients,
       round(100 * avg(pdc), 1) as avg_pdc,
       round(100.0 * count(*) filter (where pdc >= 0.8) / count(*), 1) as pct_adherent,
       count(*) filter (where pdc < 0.8) as not_adherent
from pdc
group by rollup (product_name)
order by product_name nulls last;


\echo '\n-- 4.2 prescriptions and Rx revenue by doctor specialty'
select d.specialty,
       count(distinct d.doctor_id)        as doctors,
       count(distinct pr.prescription_id) as prescriptions,
       sum(l.revenue) filter (where l.is_prescription) as rx_revenue,
       round(100 * sum(l.revenue) filter (where l.is_prescription)
                 / sum(sum(l.revenue) filter (where l.is_prescription)) over (), 1) as pct_rx_revenue,
       mode() within group (order by l.category_name) filter (where l.is_prescription) as main_category
from prescriptions pr
join doctors d using (doctor_id)
join orders o on o.prescription_id = pr.prescription_id
join v_order_lines l on l.order_id = o.order_id
group by 1
order by rx_revenue desc;


\echo '\n-- 4.3 products bought together (support / lift)'
-- lift = P(A and B) / (P(A) * P(B)), > 1 means they go together more than by chance
-- min 50 baskets per pair to filter out noise
with lines as (
    select order_id, product_name from v_order_lines
), n as (
    select count(distinct order_id)::numeric as n_orders from lines
), freq as (
    select product_name, count(*) as cnt from lines group by 1
), pairs as (
    select a.product_name as product_a, b.product_name as product_b, count(*) as together
    from lines a
    join lines b on a.order_id = b.order_id and a.product_name < b.product_name
    group by 1, 2
    having count(*) >= 50
)
select p.product_a, p.product_b, p.together,
       round(100 * p.together / n.n_orders, 2)          as support_pct,
       round(p.together * n.n_orders / (fa.cnt * fb.cnt), 2) as lift
from pairs p
cross join n
join freq fa on fa.product_name = p.product_a
join freq fb on fb.product_name = p.product_b
order by lift desc
limit 10;


\echo '\n-- 4.4 price increase 2025 (+4%): volume vs revenue by category'
-- like-for-like stores only, last row = all categories
select coalesce(category_name, 'TOTAL') as category_name,
       sum(quantity) filter (where order_date <  '2025-01-01') as units_2024,
       sum(quantity) filter (where order_date >= '2025-01-01') as units_2025,
       round(100 * (sum(quantity) filter (where order_date >= '2025-01-01')::numeric
                  / sum(quantity) filter (where order_date <  '2025-01-01') - 1), 1) as units_chg_pct,
       round(100 * (sum(revenue) filter (where order_date >= '2025-01-01')
                  / sum(revenue) filter (where order_date <  '2025-01-01') - 1), 1) as revenue_chg_pct
from v_order_lines
where store_id in (select store_id from stores where opened_on < '2024-01-01')
group by rollup (category_name)
order by category_name is null, units_chg_pct desc;
