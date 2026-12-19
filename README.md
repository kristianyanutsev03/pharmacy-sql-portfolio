# Pharmacy chain sales analysis (PostgreSQL)

SQL project on two years of sales data (2024-2025) for a pharmacy chain with 12 stores in 6 Bulgarian
cities. I built the database, filled it with simulated data, and then used it to answer the questions a
pharmacy chain's management would actually ask: where the growth comes from, how seasonal the business
is, which customers matter, and whether chronic patients refill their medicines on time.

I picked a pharmacy because I'm interested in healthcare data and wanted a project where domain
knowledge matters too, for example in the medication adherence (PDC) part.

About the data: I couldn't find public order-level pharmacy sales data, so the dataset is simulated
in SQL (`sql/02_seed_data.sql`). I added patterns on purpose (flu season, tourist season on the coast,
a price increase, patients who stop refilling) so I could check whether my queries pick them up.
Stores, suppliers and people are made up.

## Database

~70k orders, ~119k order lines, ~14k prescriptions, 3,000 loyalty card customers, 36 products.

```mermaid
erDiagram
    regions ||--o{ stores : ""
    stores ||--o{ orders : ""
    stores ||--o{ inventory : ""
    customers ||--o{ orders : ""
    customers ||--o{ prescriptions : ""
    doctors ||--o{ prescriptions : ""
    prescriptions |o--o| orders : ""
    orders ||--|{ order_items : ""
    products ||--o{ order_items : ""
    products ||--o{ inventory : ""
    categories ||--o{ products : ""
    suppliers ||--o{ products : ""
    products ||--o{ price_change_log : ""
```

A few decisions worth mentioning:

- product categories use the ATC classification (1st level), supplements are a separate group
- `orders.customer_id` can be NULL, because about a third of people in a pharmacy don't use a loyalty card
- one prescription can be filled only once (`UNIQUE` on `orders.prescription_id`)
- `products.pack_days` = how many days one pack lasts, needed for the adherence calculation
- times are stored as `timestamptz` and converted to Sofia time in the queries

In `sql/03_views_functions.sql` there is a view with revenue/cost/margin per order line that all the
analysis queries use, a materialized view with monthly KPIs per store (for a dashboard), a procedure
that recalculates loyalty tiers, and three triggers: you can't sell a prescription-only medicine without
a valid prescription, a sale reduces stock (and fails if there isn't enough), and price changes are
logged.

`sql/04_checks.sql` checks the data (no orders without items, no Rx sold without a prescription, totals
match between the view and the raw tables, etc.) and tests the triggers. These checks were useful: one
of them found orders at 07:00 on the day the clocks change in October, which turned out to be a time
zone bug in how I generated the timestamps.

## Findings

### Sales

![monthly revenue](images/monthly_revenue.png)

- Revenue was about €986k over the two years. Every store that was open for the full period grew in
  2025, from +3.7% (Stara Zagora) to +14.9% (Ruse). The two biggest stores (Sofia Center, Plovdiv Old
  Town) are in the bottom half, at +4.1% and +5.4%.
- Most of that growth is price, not volume: in the stores open both years revenue grew 6.7%, but units
  sold only 1.9%. Most of the difference is the 4% price increase in January 2025.
- Gross margin went from about 41.8% to 44.2% in January 2025 because of the price increase. Volume
  didn't drop after it: units went up in 7 of 9 categories, and the two that went down fell only a
  little (dermatology -2.3%, musculo-skeletal -0.9%).
- 19 of the 36 products make 80% of revenue. The bottom 8 products make only about 5%.

### Seasonality and operations

![seasonality](images/seasonality.png)

- Respiratory products and antibiotics are about 45% of sales in December-January and only 14% in
  summer. Stock and promotions for these should be planned from October.
- The coastal stores (Varna, Burgas) get about 30% more orders per day in July-August, while inland
  stores get about 9% fewer. Summer staffing should move towards the coast.
- On weekdays the traffic is almost flat from 08:00 to 20:00. Sundays are about a third lower and the
  last two hours of the day are half as busy as the rest.
- The two new stores reached around 50% of a comparable mature store's monthly revenue after 3 months
  and 80-95% after 6 months.
- 10 store/product combinations will run out before the supplier can deliver (4 are already at zero).

### Customers

- RFM segmentation: the "champions" group is 24% of card holders but brings 52% of card holder revenue.
  There are 480 "at risk" customers (used to buy often, nothing in the last ~3 months) who are worth a
  win-back campaign.
- 62-74% of new customers buy again in the next quarter.
- Loyalty members don't spend more per visit than anonymous shoppers: €13.67 vs €13.52 average basket
  (OTC-only visits). Basic-tier members even spend a bit less (€12.88). The value of the card is in how
  often people come back, not in bigger baskets.

### Pharmacy

![adherence](images/adherence.png)

- Adherence: I measured PDC (proportion of days covered) for 443 patients on chronic medicines. The
  average is 74% and only 56% of the patients reach the usual 80% cut-off. The other 196 patients are
  a group the pharmacists could contact about refills.
- Cross-selling: antibiotics and probiotics are bought together about 7 times more often than you
  would expect by chance (lift around 7). This is the strongest pair in the data and fits what
  pharmacists normally recommend, so it could become a standard prompt at the till.
- GPs write about 63% of the prescriptions, mostly antibiotics. Pulmonologists are second.

## How to run

PostgreSQL 14+ (I used 19).

```bash
createdb pharmacy_portfolio
psql -d pharmacy_portfolio -f run_all.sql
```

This builds everything and runs the checks and all the queries (takes 10-20 seconds). The output I
got is in `results/`. The charts are made with `python scripts/make_charts.py` (pandas + matplotlib).

```
sql/        schema, data generation, views/functions/triggers, checks
analysis/   01_sales, 02_seasonality_operations, 03_customers, 04_pharmacy
scripts/    chart script
results/    query output
images/     charts used above
```

## Limitations / next steps

- The data is simulated, so the findings show that the analysis works, not real market facts.
  The next step would be to run the same queries on real data.
- PDC here assumes one pack = 30 (or 28) days and that patients buy only in this chain.
- I'd like to connect Power BI to `mv_store_monthly_kpis` and build a dashboard for store managers.
- With more data, partitioning `orders` by month and checking query plans with `EXPLAIN ANALYZE`.
