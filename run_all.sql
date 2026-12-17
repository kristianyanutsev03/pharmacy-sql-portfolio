-- builds everything from scratch:
--   createdb pharmacy_portfolio
--   psql -d pharmacy_portfolio -f run_all.sql
\set ON_ERROR_STOP on
\ir sql/01_schema.sql
\ir sql/02_seed_data.sql
\ir sql/03_views_functions.sql
\ir sql/04_checks.sql
\ir analysis/01_sales.sql
\ir analysis/02_seasonality_operations.sql
\ir analysis/03_customers.sql
\ir analysis/04_pharmacy.sql
