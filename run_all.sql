-- Build the whole project in one go:
--   createdb pharmacy_portfolio
--   psql -d pharmacy_portfolio -f run_all.sql
\set ON_ERROR_STOP on
\timing off
\ir sql/01_schema.sql
\ir sql/02_seed.sql
\ir sql/03_objects.sql
\ir sql/05_tests.sql
\ir sql/04_analysis.sql
