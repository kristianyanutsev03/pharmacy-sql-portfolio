-- Sales performance
-- Period: Jan 2024 - Dec 2025, amounts in EUR (incl. discounts, excl. VAT)

set search_path to pharmacy;
\pset footer off


\echo '\n-- 1.1 monthly revenue, margin, MoM growth'
with monthly as (
    select date_trunc('month', order_date)::date as month,
           sum(revenue)      as revenue,
           sum(gross_profit) as gross_profit
    from v_order_lines
    group by 1
)
select to_char(month, 'YYYY-MM') as month,
       revenue,
       round(100 * gross_profit / revenue, 1) as margin_pct,
       round(100 * (revenue / nullif(lag(revenue) over (order by month), 0) - 1), 1) as mom_pct
from monthly
order by month;
-- margin steps up in Jan 2025 -> that's the 4% list price increase (costs unchanged)


\echo '\n-- 1.2 YoY growth by store'
-- only stores open the full 2 years, otherwise Lozenets / Sea Garden distort the ranking
select store_name,
       sum(revenue) filter (where order_date <  '2025-01-01') as rev_2024,
       sum(revenue) filter (where order_date >= '2025-01-01') as rev_2025,
       round(100 * (sum(revenue) filter (where order_date >= '2025-01-01')
                  / sum(revenue) filter (where order_date <  '2025-01-01') - 1), 1) as yoy_pct,
       rank() over (order by sum(revenue) filter (where order_date >= '2025-01-01')
                           / sum(revenue) filter (where order_date <  '2025-01-01') desc) as rnk
from v_order_lines
where store_id in (select store_id from stores where opened_on < '2024-01-01')
group by store_name
order by rnk;


\echo '\n-- 1.3 top 3 products per category (2025)'
with product_rev as (
    select category_name, product_name, sum(revenue) as revenue
    from v_order_lines
    where order_date >= '2025-01-01'
    group by 1, 2
), ranked as (
    select *,
           dense_rank() over (partition by category_name order by revenue desc) as rnk,
           round(100 * revenue / sum(revenue) over (partition by category_name), 1) as pct_of_cat
    from product_rev
)
select category_name, rnk, product_name, revenue, pct_of_cat
from ranked
where rnk <= 3
order by category_name, rnk;


\echo '\n-- 1.4 ABC classification (whole period)'
-- A = products making up the first 80% of revenue, B = next 15%, C = rest
with product_rev as (
    select product_name, sum(revenue) as revenue
    from v_order_lines
    group by 1
), cum as (
    select product_name, revenue,
           round(100 * sum(revenue) over (order by revenue desc rows unbounded preceding)
                     / sum(revenue) over (), 1) as cum_pct
    from product_rev
)
select case when cum_pct <= 80 then 'A'
            when cum_pct <= 95 then 'B'
            else 'C' end as abc,
       count(*)     as products,
       sum(revenue) as revenue,
       string_agg(product_name, ', ' order by revenue desc) filter (where cum_pct <= 40) as top_sellers
from cum
group by 1
order by 1;
