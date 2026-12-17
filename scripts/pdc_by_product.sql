-- same PDC logic as analysis/04_pharmacy.sql (4.1), per product, used for the chart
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
select product_name, count(*) as patients, round(100 * avg(pdc), 1) as avg_pdc
from pdc
group by 1;
