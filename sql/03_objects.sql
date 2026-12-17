-- =====================================================================
-- 03_objects.sql  —  Views, materialized view, functions, procedure,
-- triggers. Created after the seed so the bulk load is not slowed down.
-- =====================================================================
SET search_path TO pharmacy;

-- ---------------------------------------------------------------------
-- View: one row per order line with revenue, cost and margin.
-- Every analysis query builds on this, so the revenue formula lives in
-- exactly one place.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_order_lines AS
SELECT o.order_id,
       o.ordered_at,
       (o.ordered_at AT TIME ZONE 'Europe/Sofia')::date             AS order_date,
       o.store_id,
       s.store_name,
       s.city,
       o.customer_id,
       o.prescription_id IS NOT NULL                                AS is_rx_order,
       oi.product_id,
       p.product_name,
       c.category_name,
       p.is_prescription,
       oi.quantity,
       oi.unit_price,
       oi.discount_pct,
       round(oi.quantity * oi.unit_price * (1 - oi.discount_pct / 100), 2)               AS revenue,
       round(oi.quantity * p.unit_cost, 2)                                               AS cost,
       round(oi.quantity * oi.unit_price * (1 - oi.discount_pct / 100)
             - oi.quantity * p.unit_cost, 2)                                             AS gross_profit
FROM orders o
JOIN order_items oi USING (order_id)
JOIN products   p  USING (product_id)
JOIN categories c  USING (category_id)
JOIN stores     s  ON s.store_id = o.store_id;

-- ---------------------------------------------------------------------
-- Materialized view: monthly KPIs per store, for dashboards.
-- Refresh with:  REFRESH MATERIALIZED VIEW CONCURRENTLY mv_store_monthly_kpis;
-- ---------------------------------------------------------------------
DROP MATERIALIZED VIEW IF EXISTS mv_store_monthly_kpis;
CREATE MATERIALIZED VIEW mv_store_monthly_kpis AS
SELECT store_id,
       store_name,
       date_trunc('month', order_date)::date        AS month,
       count(DISTINCT order_id)                      AS orders,
       count(DISTINCT customer_id)                   AS identified_customers,
       sum(revenue)                                  AS revenue,
       sum(gross_profit)                             AS gross_profit,
       round(sum(revenue) / count(DISTINCT order_id), 2) AS avg_basket
FROM v_order_lines
GROUP BY store_id, store_name, date_trunc('month', order_date);

CREATE UNIQUE INDEX ON mv_store_monthly_kpis (store_id, month);   -- needed for CONCURRENTLY

-- ---------------------------------------------------------------------
-- Function: customer lifetime summary (set-returning, SQL language)
--   SELECT * FROM fn_customer_summary(42);
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_customer_summary(p_customer_id integer)
RETURNS TABLE (customer_id integer, full_name text, orders bigint, revenue numeric,
               first_order date, last_order date, favourite_category text)
LANGUAGE sql STABLE
SET search_path = pharmacy AS
$$
    SELECT c.customer_id,
           c.first_name || ' ' || c.last_name,
           count(DISTINCT l.order_id),
           coalesce(sum(l.revenue), 0),
           min(l.order_date),
           max(l.order_date),
           (SELECT l2.category_name FROM v_order_lines l2
             WHERE l2.customer_id = c.customer_id
             GROUP BY l2.category_name ORDER BY sum(l2.revenue) DESC LIMIT 1)
    FROM customers c
    LEFT JOIN v_order_lines l ON l.customer_id = c.customer_id
    WHERE c.customer_id = p_customer_id
    GROUP BY c.customer_id, c.first_name, c.last_name;
$$;

-- ---------------------------------------------------------------------
-- Procedure: recompute loyalty tiers from trailing-12-month spend.
--   CALL sp_refresh_loyalty_tiers(date '2025-12-31');
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_refresh_loyalty_tiers(p_as_of date DEFAULT current_date)
LANGUAGE plpgsql
SET search_path = pharmacy AS
$$
DECLARE
    v_changed integer;
BEGIN
    WITH spend AS (
        SELECT customer_id, sum(revenue) AS spend_12m
        FROM v_order_lines
        WHERE customer_id IS NOT NULL
          AND order_date >  p_as_of - interval '12 months'
          AND order_date <= p_as_of
        GROUP BY customer_id
    ),
    new_tiers AS (
        SELECT cu.customer_id,
               CASE WHEN coalesce(s.spend_12m, 0) >= 250 THEN 'gold'
                    WHEN coalesce(s.spend_12m, 0) >= 100 THEN 'silver'
                    ELSE 'basic' END AS tier
        FROM customers cu
        LEFT JOIN spend s USING (customer_id)
    )
    UPDATE customers c
    SET loyalty_tier = nt.tier
    FROM new_tiers nt
    WHERE nt.customer_id = c.customer_id
      AND c.loyalty_tier <> nt.tier;          -- only touch rows that actually change

    GET DIAGNOSTICS v_changed = ROW_COUNT;
    RAISE NOTICE 'Loyalty tiers refreshed as of %: % customers changed tier', p_as_of, v_changed;
END;
$$;

-- ---------------------------------------------------------------------
-- Trigger 1: a prescription-only medicine can only be sold on an order
-- that carries a prescription valid on the day of sale.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_check_prescription() RETURNS trigger
LANGUAGE plpgsql
SET search_path = pharmacy AS
$$
DECLARE
    v_is_rx     boolean;
    v_rx_ok     boolean;
BEGIN
    SELECT is_prescription INTO v_is_rx FROM products WHERE product_id = NEW.product_id;
    IF NOT v_is_rx THEN
        RETURN NEW;
    END IF;

    SELECT (o.ordered_at AT TIME ZONE 'Europe/Sofia')::date BETWEEN pr.issued_on AND pr.valid_until
      INTO v_rx_ok
    FROM orders o
    LEFT JOIN prescriptions pr ON pr.prescription_id = o.prescription_id
    WHERE o.order_id = NEW.order_id;

    IF v_rx_ok IS NOT TRUE THEN
        RAISE EXCEPTION 'Product % is prescription-only: order % has no valid prescription',
                        NEW.product_id, NEW.order_id
              USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER order_items_check_prescription
BEFORE INSERT OR UPDATE OF product_id ON order_items
FOR EACH ROW EXECUTE FUNCTION trg_check_prescription();

-- ---------------------------------------------------------------------
-- Trigger 2: selling an item decrements store stock; overselling fails.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_decrement_inventory() RETURNS trigger
LANGUAGE plpgsql
SET search_path = pharmacy AS
$$
DECLARE
    v_store smallint;
BEGIN
    SELECT store_id INTO v_store FROM orders WHERE order_id = NEW.order_id;

    UPDATE inventory
    SET qty_on_hand = qty_on_hand - NEW.quantity,
        updated_at  = now()
    WHERE store_id = v_store
      AND product_id = NEW.product_id
      AND qty_on_hand >= NEW.quantity;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Insufficient stock for product % in store %', NEW.product_id, v_store
              USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER order_items_decrement_inventory
AFTER INSERT ON order_items
FOR EACH ROW EXECUTE FUNCTION trg_decrement_inventory();

-- ---------------------------------------------------------------------
-- Trigger 3: audit every list-price change.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_log_price_change() RETURNS trigger
LANGUAGE plpgsql
SET search_path = pharmacy AS
$$
BEGIN
    INSERT INTO price_change_log (product_id, old_price, new_price)
    VALUES (NEW.product_id, OLD.list_price, NEW.list_price);
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER products_log_price_change
AFTER UPDATE OF list_price ON products
FOR EACH ROW
WHEN (OLD.list_price IS DISTINCT FROM NEW.list_price)
EXECUTE FUNCTION trg_log_price_change();

-- Assign initial loyalty tiers as of the end of the data period
CALL sp_refresh_loyalty_tiers(date '2025-12-31');
