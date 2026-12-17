-- =====================================================================
-- 05_tests.sql  —  Data-quality checks and business-rule tests.
-- Every check raises an exception on failure, so a clean run = all passed.
-- Everything runs inside a transaction that is rolled back: no side effects.
-- =====================================================================
SET search_path TO pharmacy;
BEGIN;

-- ---------------------------------------------------------------------
-- 1. Data-quality checks on the loaded data
-- ---------------------------------------------------------------------
DO $$
DECLARE
    n bigint;
BEGIN
    -- every order has at least one line
    SELECT count(*) INTO n FROM orders o
    WHERE NOT EXISTS (SELECT 1 FROM order_items i WHERE i.order_id = o.order_id);
    IF n > 0 THEN RAISE EXCEPTION 'FAIL: % orders without items', n; END IF;
    RAISE NOTICE 'PASS  every order has at least one line';

    -- no prescription-only product sold without a prescription
    SELECT count(*) INTO n
    FROM order_items i JOIN products p USING (product_id) JOIN orders o USING (order_id)
    WHERE p.is_prescription AND o.prescription_id IS NULL;
    IF n > 0 THEN RAISE EXCEPTION 'FAIL: % Rx lines without prescription', n; END IF;
    RAISE NOTICE 'PASS  no Rx product sold without a prescription';

    -- prescription was valid on the day it was filled and belongs to the same customer
    SELECT count(*) INTO n
    FROM orders o JOIN prescriptions pr USING (prescription_id)
    WHERE (o.ordered_at AT TIME ZONE 'Europe/Sofia')::date NOT BETWEEN pr.issued_on AND pr.valid_until
       OR o.customer_id IS DISTINCT FROM pr.customer_id;
    IF n > 0 THEN RAISE EXCEPTION 'FAIL: % orders with an invalid prescription', n; END IF;
    RAISE NOTICE 'PASS  prescriptions valid on fill date and owned by the buyer';

    -- no order placed before the store opened or outside the data period
    SELECT count(*) INTO n FROM orders o JOIN stores s USING (store_id)
    WHERE (o.ordered_at AT TIME ZONE 'Europe/Sofia')::date < s.opened_on
       OR o.ordered_at NOT BETWEEN '2024-01-01 00:00+02' AND '2026-01-01 00:00+02';
    IF n > 0 THEN RAISE EXCEPTION 'FAIL: % orders outside store/data dates', n; END IF;
    RAISE NOTICE 'PASS  all orders inside store opening and data period';

    -- opening hours 08:00-21:00 local time
    SELECT count(*) INTO n FROM orders
    WHERE extract(hour FROM ordered_at AT TIME ZONE 'Europe/Sofia') NOT BETWEEN 8 AND 20;
    IF n > 0 THEN RAISE EXCEPTION 'FAIL: % orders outside opening hours', n; END IF;
    RAISE NOTICE 'PASS  all orders inside opening hours';

    -- customers only buy after they signed up
    SELECT count(*) INTO n FROM orders o JOIN customers c USING (customer_id)
    WHERE (o.ordered_at AT TIME ZONE 'Europe/Sofia')::date < c.signup_date;
    IF n > 0 THEN RAISE EXCEPTION 'FAIL: % orders before customer signup', n; END IF;
    RAISE NOTICE 'PASS  no purchases before customer signup';

    -- revenue reconciles: view total = raw table total
    SELECT abs((SELECT sum(revenue) FROM v_order_lines)
             - (SELECT sum(round(quantity * unit_price * (1 - discount_pct / 100), 2)) FROM order_items))
      INTO n;
    IF n > 0 THEN RAISE EXCEPTION 'FAIL: view revenue does not reconcile'; END IF;
    RAISE NOTICE 'PASS  v_order_lines revenue reconciles with order_items';

    -- materialized view matches the view
    SELECT abs((SELECT sum(revenue) FROM mv_store_monthly_kpis) - (SELECT sum(revenue) FROM v_order_lines))
      INTO n;
    IF n > 0 THEN RAISE EXCEPTION 'FAIL: materialized view is stale'; END IF;
    RAISE NOTICE 'PASS  mv_store_monthly_kpis matches v_order_lines';
END $$;

-- ---------------------------------------------------------------------
-- 2. Trigger tests (each failing insert is caught; the rest is rolled back)
-- ---------------------------------------------------------------------
DO $$
DECLARE
    v_order   integer;
    v_rx      integer;
    v_otc     integer := (SELECT product_id FROM products WHERE product_name = 'Paracetamol 500mg x20');
    v_amox    integer := (SELECT product_id FROM products WHERE product_name = 'Amoxicillin 500mg x16');
    v_stock   integer;
BEGIN
    -- a) OTC sale succeeds and decrements stock by the quantity sold
    INSERT INTO orders (store_id, ordered_at, payment_method)
    VALUES (1, '2025-12-31 12:00+02', 'card') RETURNING order_id INTO v_order;

    UPDATE inventory SET qty_on_hand = 50 WHERE store_id = 1 AND product_id = v_otc;
    INSERT INTO order_items (order_id, product_id, quantity, unit_price) VALUES (v_order, v_otc, 3, 3.02);
    SELECT qty_on_hand INTO v_stock FROM inventory WHERE store_id = 1 AND product_id = v_otc;
    IF v_stock <> 47 THEN RAISE EXCEPTION 'FAIL: stock is %, expected 47', v_stock; END IF;
    RAISE NOTICE 'PASS  OTC sale accepted and stock decremented (50 -> 47)';

    -- b) Rx product on an order without prescription is rejected
    BEGIN
        INSERT INTO order_items (order_id, product_id, quantity, unit_price) VALUES (v_order, v_amox, 1, 7.70);
        RAISE EXCEPTION 'FAIL: Rx product accepted without prescription';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS  Rx product rejected without prescription (%)', SQLERRM;
    END;

    -- c) Rx product with an expired prescription is rejected
    INSERT INTO prescriptions (customer_id, doctor_id, issued_on, valid_until)
    VALUES (1, 1, '2025-10-01', '2025-10-31') RETURNING prescription_id INTO v_rx;
    INSERT INTO orders (store_id, customer_id, prescription_id, ordered_at, payment_method)
    VALUES (1, 1, v_rx, '2025-12-31 12:00+02', 'card') RETURNING order_id INTO v_order;
    BEGIN
        INSERT INTO order_items (order_id, product_id, quantity, unit_price) VALUES (v_order, v_amox, 1, 7.70);
        RAISE EXCEPTION 'FAIL: Rx product accepted with expired prescription';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS  Rx product rejected with expired prescription';
    END;

    -- d) Overselling is rejected
    UPDATE inventory SET qty_on_hand = 2 WHERE store_id = 1 AND product_id = v_otc;
    INSERT INTO orders (store_id, ordered_at, payment_method)
    VALUES (1, '2025-12-31 12:00+02', 'cash') RETURNING order_id INTO v_order;
    BEGIN
        INSERT INTO order_items (order_id, product_id, quantity, unit_price) VALUES (v_order, v_otc, 5, 3.02);
        RAISE EXCEPTION 'FAIL: oversell accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS  overselling rejected (stock 2, requested 5)';
    END;

    -- e) Price change is written to the audit log
    UPDATE products SET list_price = list_price + 0.50 WHERE product_id = v_otc;
    IF NOT EXISTS (SELECT 1 FROM price_change_log WHERE product_id = v_otc) THEN
        RAISE EXCEPTION 'FAIL: price change not audited';
    END IF;
    RAISE NOTICE 'PASS  price change written to price_change_log';

    -- f) A CHECK constraint blocks selling below cost
    BEGIN
        UPDATE products SET list_price = 0.01 WHERE product_id = v_otc;
        RAISE EXCEPTION 'FAIL: price below cost accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS  price below cost rejected by CHECK constraint';
    END;
END $$;

ROLLBACK;
\echo 'All tests passed.'
