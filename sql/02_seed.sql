-- =====================================================================
-- 02_seed.sql  —  Reproducible synthetic data (2024-01-01 .. 2025-12-31)
-- Pure SQL, no external files. setseed() makes every run identical.
-- Realistic patterns are built in on purpose so the analysis has
-- something to find: winter cold & flu season, a summer tourist peak in
-- coastal cities, weekend dips, two new stores, a 4 % price rise in 2025,
-- and a group of chronic patients with good and poor refill adherence.
-- =====================================================================
SET search_path TO pharmacy;
SELECT setseed(0.42);

-- ---------------------------------------------------------------------
-- Dimensions
-- ---------------------------------------------------------------------
INSERT INTO regions (region_name) VALUES
    ('South-West'), ('South-Central'), ('North-East'), ('South-East');

INSERT INTO stores (store_name, city, region_id, store_type, opened_on)
SELECT v.store_name, v.city, r.region_id, v.store_type, v.opened_on::date
FROM (VALUES
    ('Sofia Center',        'Sofia',        'South-West',    'flagship', '2015-03-01'),
    ('Sofia Mladost',       'Sofia',        'South-West',    'standard', '2018-09-15'),
    ('Sofia Lyulin',        'Sofia',        'South-West',    'standard', '2019-05-20'),
    ('Sofia Lozenets',      'Sofia',        'South-West',    'standard', '2024-06-01'),
    ('Plovdiv Old Town',    'Plovdiv',      'South-Central', 'flagship', '2016-04-10'),
    ('Plovdiv Trakia',      'Plovdiv',      'South-Central', 'small',    '2020-02-01'),
    ('Stara Zagora Center', 'Stara Zagora', 'South-Central', 'small',    '2021-07-01'),
    ('Varna Center',        'Varna',        'North-East',    'standard', '2017-06-01'),
    ('Varna Sea Garden',    'Varna',        'North-East',    'small',    '2025-03-15'),
    ('Ruse Danube',         'Ruse',         'North-East',    'small',    '2019-11-11'),
    ('Burgas Center',       'Burgas',       'South-East',    'standard', '2017-03-01'),
    ('Burgas Sunny Coast',  'Burgas',       'South-East',    'standard', '2022-05-01')
) AS v(store_name, city, region_name, store_type, opened_on)
JOIN regions r USING (region_name);

INSERT INTO suppliers (supplier_name, country, lead_time_days) VALUES
    ('Balkan Pharma Distribution', 'Bulgaria', 2),
    ('Danube Health Supply',       'Romania',  5),
    ('Rila Generics',              'Bulgaria', 3),
    ('Adriatic MedTrade',          'Croatia',  7),
    ('EuroVit Nutrition',          'Germany', 10);

INSERT INTO categories (atc_code, category_name) VALUES
    ('A', 'Alimentary tract & metabolism'),
    ('B', 'Blood & blood-forming organs'),
    ('C', 'Cardiovascular system'),
    ('D', 'Dermatologicals'),
    ('J', 'Anti-infectives (systemic)'),
    ('M', 'Musculo-skeletal system'),
    ('N', 'Nervous system'),
    ('R', 'Respiratory system'),
    (NULL, 'Vitamins & supplements');

-- popularity = relative weight used only by this generator
CREATE TEMP TABLE product_seed (
    product_name text, active_ingredient text, cat text, rx boolean,
    pack_days smallint, unit_cost numeric, list_price numeric,
    supplier smallint, popularity numeric
);
INSERT INTO product_seed VALUES
    ('Omeprazole 20mg x14',          'omeprazole',            'A', false, NULL, 2.40,  6.90, 3, 5),
    ('Metformin 850mg x60',          'metformin',             'A', true,  30,   2.10,  5.80, 3, 3),
    ('Loperamide 2mg x10',           'loperamide',            'A', false, NULL, 1.20,  3.90, 1, 3),
    ('Aspirin Cardio 100mg x30',     'acetylsalicylic acid',  'B', false, NULL, 1.50,  4.20, 1, 5),
    ('Clopidogrel 75mg x28',         'clopidogrel',           'B', true,  28,   4.20, 11.50, 4, 2),
    ('Atorvastatin 20mg x30',        'atorvastatin',          'C', true,  30,   3.10,  9.80, 3, 4),
    ('Amlodipine 5mg x30',           'amlodipine',            'C', true,  30,   1.60,  5.20, 3, 4),
    ('Bisoprolol 5mg x30',           'bisoprolol',            'C', true,  30,   1.90,  6.10, 1, 4),
    ('Lisinopril 10mg x30',          'lisinopril',            'C', true,  30,   1.70,  5.50, 2, 3),
    ('Clotrimazole cream 1% 20g',    'clotrimazole',          'D', false, NULL, 1.90,  5.40, 2, 2),
    ('Hydrocortisone cream 1% 15g',  'hydrocortisone',        'D', false, NULL, 2.20,  6.30, 2, 2),
    ('Panthenol spray 130g',         'dexpanthenol',          'D', false, NULL, 4.50, 11.90, 4, 3),
    ('Amoxicillin 500mg x16',        'amoxicillin',           'J', true,  NULL, 2.60,  7.40, 1, 3),
    ('Azithromycin 500mg x3',        'azithromycin',          'J', true,  NULL, 3.80, 10.90, 4, 2),
    ('Ciprofloxacin 500mg x10',      'ciprofloxacin',         'J', true,  NULL, 2.90,  8.60, 2, 1),
    ('Ibuprofen 400mg x20',          'ibuprofen',             'M', false, NULL, 1.80,  4.50, 1, 9),
    ('Diclofenac gel 1% 100g',       'diclofenac',            'M', false, NULL, 3.50,  9.20, 2, 5),
    ('Naproxen 250mg x10',           'naproxen',              'M', false, NULL, 1.70,  4.80, 3, 3),
    ('Paracetamol 500mg x20',        'paracetamol',           'N', false, NULL, 1.10,  2.90, 1, 10),
    ('Sertraline 50mg x28',          'sertraline',            'N', true,  28,   3.40, 10.20, 4, 2),
    ('Zolpidem 10mg x20',            'zolpidem',              'N', true,  NULL, 2.80,  8.90, 4, 1),
    ('Pregabalin 75mg x56',          'pregabalin',            'N', true,  28,   5.10, 15.40, 3, 2),
    ('Cetirizine 10mg x10',          'cetirizine',            'R', false, NULL, 1.30,  3.80, 1, 5),
    ('Loratadine 10mg x10',          'loratadine',            'R', false, NULL, 1.20,  3.60, 2, 4),
    ('Xylometazoline nasal spray',   'xylometazoline',        'R', false, NULL, 1.60,  4.70, 1, 6),
    ('Ambroxol syrup 100ml',         'ambroxol',              'R', false, NULL, 2.40,  6.50, 3, 5),
    ('Salbutamol inhaler 100mcg',    'salbutamol',            'R', true,  NULL, 3.20,  8.40, 4, 2),
    ('Cold & Flu powder x10',        'paracetamol/phenylephrine', 'R', false, NULL, 3.10, 8.30, 1, 6),
    ('Throat lozenges x24',          'amylmetacresol',        'R', false, NULL, 2.00,  5.60, 2, 5),
    ('Vitamin C 1000mg eff. x20',    'ascorbic acid',         NULL, false, NULL, 1.80,  5.20, 5, 6),
    ('Vitamin D3 2000IU x60',        'cholecalciferol',       NULL, false, NULL, 3.00,  8.90, 5, 5),
    ('Magnesium + B6 x50',           'magnesium/pyridoxine',  NULL, false, NULL, 2.70,  7.60, 5, 5),
    ('Zinc 25mg x30',                'zinc',                  NULL, false, NULL, 2.20,  6.40, 5, 3),
    ('Omega-3 1000mg x60',           'omega-3 fatty acids',   NULL, false, NULL, 6.50, 16.90, 5, 3),
    ('Probiotic complex x10',        'lactobacillus mix',     NULL, false, NULL, 4.80, 12.90, 5, 4),
    ('Melatonin 3mg x30',            'melatonin',             NULL, false, NULL, 2.10,  6.80, 5, 3);

INSERT INTO products (product_name, active_ingredient, category_id, supplier_id,
                      is_prescription, pack_days, unit_cost, list_price)
SELECT ps.product_name, ps.active_ingredient, c.category_id, ps.supplier, ps.rx,
       ps.pack_days,
       round(ps.unit_cost * 1.6, 2),   -- wholesale cost ~ 60 % of shelf price (typical pharmacy margin)
       ps.list_price
FROM product_seed ps
JOIN categories c ON c.atc_code IS NOT DISTINCT FROM ps.cat;

-- Generator weights per product, with a seasonal profile
CREATE TEMP TABLE product_weights AS
SELECT p.product_id, p.is_prescription, p.list_price, ps.popularity,
       CASE
         WHEN ps.cat IN ('R', 'J') OR ps.product_name ~ '^(Vitamin C|Zinc)' THEN 'winter'
         WHEN ps.cat = 'D' OR ps.product_name ~ '^(Loperamide|Panthenol)'   THEN 'summer'
         ELSE 'flat'
       END AS season_profile
FROM products p JOIN product_seed ps USING (product_name);

-- Which specialties prescribe which Rx product (used to pick a realistic prescriber)
CREATE TEMP TABLE rx_specialties AS
SELECT p.product_id, p.pack_days IS NOT NULL AS is_chronic,
       CASE
         WHEN c.atc_code IN ('B', 'C')                THEN ARRAY['Cardiology', 'General Practice']
         WHEN c.atc_code = 'A'                        THEN ARRAY['Endocrinology', 'General Practice']
         WHEN c.atc_code = 'J'                        THEN ARRAY['General Practice', 'Pulmonology']
         WHEN c.atc_code = 'R'                        THEN ARRAY['Pulmonology']
         WHEN p.active_ingredient = 'pregabalin'      THEN ARRAY['Neurology']
         ELSE                                              ARRAY['Psychiatry', 'General Practice']
       END AS specialties
FROM products p JOIN categories c USING (category_id)
WHERE p.is_prescription;

-- Customers: Bulgarian names (transliterated); female surnames take '-a'
CREATE TEMP TABLE names AS SELECT
    ARRAY['Georgi','Ivan','Dimitar','Nikolay','Petar','Hristo','Stoyan','Todor','Aleksandar','Martin',
          'Kristian','Vasil','Stefan','Yordan','Plamen','Kaloyan','Viktor','Boris','Emil','Radoslav'] AS male,
    ARRAY['Maria','Ivanka','Elena','Yordanka','Desislava','Petya','Gergana','Nikol','Viktoria','Radka',
          'Teodora','Simona','Aleksandra','Mihaela','Kalina','Boryana','Svetla','Daniela','Vesela','Rositsa'] AS female,
    ARRAY['Ivanov','Georgiev','Dimitrov','Petrov','Nikolov','Hristov','Stoyanov','Todorov','Iliev','Atanasov',
          'Angelov','Kolev','Marinov','Yordanov','Popov','Vasilev','Mihaylov','Kostov','Petkov','Rusev'] AS last;

INSERT INTO customers (first_name, last_name, gender, birth_date, city, signup_date)
SELECT CASE WHEN g = 'M' THEN n.male[1 + floor(random() * 20)::int]
            ELSE n.female[1 + floor(random() * 20)::int] END,
       CASE WHEN g = 'M' OR ln LIKE '%a' THEN ln ELSE ln || 'a' END,
       g,
       date '1945-01-01' + floor(random() * 22000)::int,           -- born 1945..2005
       CASE WHEN r < 0.40 THEN 'Sofia'  WHEN r < 0.58 THEN 'Plovdiv'
            WHEN r < 0.73 THEN 'Varna'  WHEN r < 0.85 THEN 'Burgas'
            WHEN r < 0.93 THEN 'Ruse'   ELSE 'Stara Zagora' END,
       -- 55 % were already members before 2024, the rest join gradually over 2024-2025
       CASE WHEN random() < 0.55 THEN date '2022-01-01' + floor(random() * 730)::int
            ELSE date '2024-01-01' + floor(random() * 700)::int END
FROM generate_series(1, 3000) i
CROSS JOIN names n
CROSS JOIN LATERAL (SELECT CASE WHEN random() < 0.56 THEN 'F' ELSE 'M' END AS g,
                           random() AS r,
                           n.last[1 + floor(random() * 20)::int] || '' AS ln
                    WHERE i > 0) x;

INSERT INTO doctors (full_name, specialty)
SELECT 'Dr. ' || n.female[1 + floor(random() * 20)::int] || ' ' || n.last[1 + floor(random() * 19)::int] || 'a',
       (ARRAY['General Practice','General Practice','General Practice','General Practice','Cardiology',
              'Cardiology','Endocrinology','Psychiatry','Pulmonology','Neurology'])[1 + (i % 10)]
FROM generate_series(1, 40) i CROSS JOIN names n
WHERE i <= 20
UNION ALL
SELECT 'Dr. ' || n.male[1 + floor(random() * 20)::int] || ' ' || n.last[1 + floor(random() * 19)::int],
       (ARRAY['General Practice','General Practice','General Practice','General Practice','Cardiology',
              'Cardiology','Endocrinology','Psychiatry','Pulmonology','Neurology'])[1 + (i % 10)]
FROM generate_series(21, 40) i CROSS JOIN names n;

-- ---------------------------------------------------------------------
-- Order plan (built in a temp table first so ids can be pre-assigned)
-- ---------------------------------------------------------------------
-- Customers per city ordered by sign-up date: the first n of the array are
-- exactly the customers who had joined by a given day.
CREATE TEMP TABLE city_customers AS
SELECT city, array_agg(customer_id ORDER BY signup_date, customer_id) AS ids,
             array_agg(signup_date ORDER BY signup_date, customer_id) AS signups
FROM customers GROUP BY city;

-- 1) Everyday walk-in traffic
CREATE TEMP TABLE plan_walkin AS
SELECT s.store_id,
       (d + time '08:00' + random() * interval '13 hours') AT TIME ZONE 'Europe/Sofia' AS ordered_at,
       CASE WHEN random() < 0.40 OR k.members = 0 THEN NULL   -- anonymous shopper
            -- squaring random() skews visits towards long-standing, loyal members
            ELSE cc.ids[1 + floor(random() ^ 2 * k.members)::int] END AS customer_id,
       NULL::integer AS chronic_product_id,
       NULL::integer AS chronic_doctor_id
FROM stores s
JOIN city_customers cc USING (city)
CROSS JOIN LATERAL generate_series(date '2024-01-01', date '2025-12-31', interval '1 day') AS g(ts)
CROSS JOIN LATERAL (SELECT ts::date AS d) dd     -- plain date: avoids DST shifts when adding hours
CROSS JOIN LATERAL (
    SELECT (CASE s.store_type WHEN 'flagship' THEN 14 WHEN 'standard' THEN 8 ELSE 4 END)
         * (CASE WHEN extract(month FROM d) IN (12, 1, 2) THEN 1.25
                 WHEN extract(month FROM d) IN (11, 3)    THEN 1.10
                 WHEN extract(month FROM d) IN (7, 8) AND s.city IN ('Varna', 'Burgas') THEN 1.35
                 WHEN extract(month FROM d) IN (7, 8)     THEN 0.90
                 ELSE 1.0 END)
         * (CASE extract(isodow FROM d) WHEN 7 THEN 0.6 WHEN 6 THEN 0.85 ELSE 1.0 END)
         -- new stores ramp up over their first 6 months
         * least(1.0, 0.35 + (d::date - s.opened_on) / 270.0)
         * (0.7 + random() * 0.6) AS n_orders,
           (SELECT count(*) FROM unnest(cc.signups) su WHERE su <= d) AS members
) k
CROSS JOIN LATERAL generate_series(1, greatest(1, round(k.n_orders)::int)) AS o(n)
WHERE d >= s.opened_on;

-- 2) Chronic patients refilling long-term medication
CREATE TEMP TABLE chronic_patients AS
SELECT c.customer_id,
       (SELECT product_id FROM products p WHERE p.pack_days IS NOT NULL AND c.customer_id > 0
         ORDER BY random() LIMIT 1)                                            AS product_id,
       (SELECT store_id FROM stores s WHERE s.city = c.city AND s.opened_on < '2024-01-01'
          AND c.customer_id > 0 ORDER BY random() LIMIT 1)                       AS store_id,
       greatest(c.signup_date, date '2024-01-01') + floor(random() * 120)::int AS start_date,
       CASE WHEN random() < 0.70 THEN 0.97 + random() * 0.10                   -- adherent
            ELSE 1.20 + random() * 0.60 END                                    AS gap_factor,
       CASE WHEN random() < 0.20 THEN 2 + floor(random() * 6)::int ELSE 99 END AS stop_after
FROM (SELECT * FROM customers WHERE birth_date < '1975-01-01' AND signup_date < '2025-05-01'
      ORDER BY random() LIMIT 450) c;

-- each chronic patient keeps one prescriber of a matching specialty
ALTER TABLE chronic_patients ADD COLUMN doctor_id integer;
UPDATE chronic_patients cp
SET doctor_id = (SELECT d.doctor_id FROM doctors d JOIN rx_specialties rs ON d.specialty = ANY (rs.specialties)
                  WHERE rs.product_id = cp.product_id AND cp.customer_id > 0
                  ORDER BY random() LIMIT 1);

CREATE TEMP TABLE plan_chronic AS
SELECT cp.store_id,
       (greatest(date '2024-01-01',      -- +/- 2 days jitter, kept inside the data period
                 cp.start_date + round(k * p.pack_days * cp.gap_factor)::int + floor(random() * 5)::int - 2)
          + time '09:00' + random() * interval '10 hours') AT TIME ZONE 'Europe/Sofia' AS ordered_at,
       cp.customer_id, cp.product_id AS chronic_product_id, cp.doctor_id AS chronic_doctor_id
FROM chronic_patients cp
JOIN products p USING (product_id)
CROSS JOIN generate_series(0, 30) AS k
WHERE k <= cp.stop_after
  AND cp.start_date + round(k * p.pack_days * cp.gap_factor)::int + 2 <= date '2025-12-31';

CREATE TEMP TABLE plan AS
SELECT row_number() OVER (ORDER BY ordered_at)::int AS order_id, u.*,
       -- 20 % of identified walk-ins bring a one-off prescription
       (chronic_product_id IS NOT NULL OR (customer_id IS NOT NULL AND random() < 0.20)) AS is_rx,
       (ARRAY['card','card','card','cash','cash','mobile'])[1 + floor(random() * 6)::int] AS payment_method,
       CASE WHEN random() < 0.55 THEN 1 WHEN random() < 0.6 THEN 2 WHEN random() < 0.7 THEN 3 ELSE 4 END AS n_otc,
       chronic_product_id AS rx_product_id,
       chronic_doctor_id  AS doctor_id
FROM (SELECT * FROM plan_walkin UNION ALL SELECT * FROM plan_chronic) u;

-- One-off prescriptions are for acute medicines (antibiotics, inhalers, sleep aids),
-- written by a doctor whose specialty matches the medicine.
UPDATE plan pl
SET rx_product_id = (SELECT w.product_id FROM product_weights w JOIN products p USING (product_id)
                      WHERE w.is_prescription AND p.pack_days IS NULL AND pl.order_id > 0
                      ORDER BY -ln(random()) / w.popularity LIMIT 1)
WHERE pl.is_rx AND pl.rx_product_id IS NULL;

UPDATE plan pl
SET doctor_id = (SELECT d.doctor_id FROM doctors d JOIN rx_specialties rs ON d.specialty = ANY (rs.specialties)
                  WHERE rs.product_id = pl.rx_product_id AND pl.order_id > 0
                  ORDER BY random() LIMIT 1)
WHERE pl.is_rx AND pl.doctor_id IS NULL;

-- ---------------------------------------------------------------------
-- Facts
-- ---------------------------------------------------------------------
INSERT INTO prescriptions (prescription_id, customer_id, doctor_id, issued_on, valid_until)
SELECT order_id, customer_id, doctor_id, issued_on, issued_on + 30   -- valid for 30 days
FROM (SELECT *, (ordered_at AT TIME ZONE 'Europe/Sofia')::date - floor(random() * 8)::int AS issued_on
      FROM plan WHERE is_rx) x;

INSERT INTO orders (order_id, store_id, customer_id, prescription_id, ordered_at, payment_method)
SELECT order_id, store_id, customer_id, CASE WHEN is_rx THEN order_id END, ordered_at, payment_method
FROM plan;

-- Prescription line
INSERT INTO order_items (order_id, product_id, quantity, unit_price, discount_pct)
SELECT pl.order_id, pl.rx_product_id, 1,
       round(pw.list_price * CASE WHEN pl.ordered_at >= '2025-01-01' THEN 1.04 ELSE 1 END, 2),
       0
FROM plan pl
JOIN product_weights pw ON pw.product_id = pl.rx_product_id
WHERE pl.is_rx;

-- Pharmacists recommend a probiotic with antibiotics: 60 % of antibiotic orders take one
INSERT INTO order_items (order_id, product_id, quantity, unit_price, discount_pct)
SELECT pl.order_id, pw.product_id, 1,
       round(pw.list_price * CASE WHEN pl.ordered_at >= '2025-01-01' THEN 1.04 ELSE 1 END, 2),
       0
FROM plan pl
JOIN products rx ON rx.product_id = pl.rx_product_id
JOIN categories c ON c.category_id = rx.category_id AND c.atc_code = 'J'
JOIN products pr ON pr.product_name = 'Probiotic complex x10'
JOIN product_weights pw ON pw.product_id = pr.product_id
WHERE random() < 0.60;

-- Over-the-counter lines: weighted sampling without replacement
-- (Efraimidis-Spirakis: ORDER BY -ln(random()) / weight), with seasonality.
-- Chronic refills add an OTC item only 30 % of the time.
INSERT INTO order_items (order_id, product_id, quantity, unit_price, discount_pct)
SELECT pl.order_id, otc.product_id,
       CASE WHEN random() < 0.78 THEN 1 WHEN random() < 0.8 THEN 2 ELSE 3 END,
       round(otc.list_price * CASE WHEN pl.ordered_at >= '2025-01-01' THEN 1.04 ELSE 1 END, 2),
       CASE WHEN random() < 0.12 THEN 10 WHEN random() < 0.03 THEN 20 ELSE 0 END
FROM plan pl
CROSS JOIN LATERAL (
    SELECT w.product_id, w.list_price
    FROM product_weights w
    WHERE NOT w.is_prescription
      AND NOT EXISTS (SELECT 1 FROM order_items x            -- skip a probiotic already added
                      WHERE x.order_id = pl.order_id AND x.product_id = w.product_id)
    ORDER BY -ln(random()) / (w.popularity * CASE
        WHEN w.season_profile = 'winter' AND extract(month FROM pl.ordered_at) IN (11, 12, 1, 2, 3) THEN 3.0
        WHEN w.season_profile = 'winter' AND extract(month FROM pl.ordered_at) IN (6, 7, 8)        THEN 0.4
        WHEN w.season_profile = 'summer' AND extract(month FROM pl.ordered_at) IN (6, 7, 8)        THEN 3.0
        ELSE 1.0 END)
    LIMIT CASE WHEN pl.chronic_product_id IS NOT NULL THEN (random() < 0.30)::int
               WHEN pl.is_rx THEN pl.n_otc - 1
               ELSE pl.n_otc END
) otc;

-- Inventory snapshot (some products deliberately below reorder level)
INSERT INTO inventory (store_id, product_id, qty_on_hand, reorder_level, updated_at)
SELECT s.store_id, p.product_id,
       floor(random() * CASE s.store_type WHEN 'flagship' THEN 260 WHEN 'standard' THEN 160 ELSE 90 END)::int,
       CASE s.store_type WHEN 'flagship' THEN 40 WHEN 'standard' THEN 25 ELSE 12 END,
       timestamptz '2025-12-31 21:00+02'
FROM stores s CROSS JOIN products p;

-- Customers sign up shortly before (or on) their first purchase
UPDATE customers c
SET signup_date = f.first_day - floor(random() * 20)::int
FROM (SELECT customer_id, min(ordered_at AT TIME ZONE 'Europe/Sofia')::date AS first_day
      FROM orders WHERE customer_id IS NOT NULL GROUP BY customer_id) f
WHERE f.customer_id = c.customer_id AND c.signup_date > f.first_day;

-- Move identity sequences past the explicitly inserted ids
SELECT setval(pg_get_serial_sequence('pharmacy.orders', 'order_id'),        (SELECT max(order_id) FROM orders));
SELECT setval(pg_get_serial_sequence('pharmacy.prescriptions', 'prescription_id'), (SELECT max(prescription_id) FROM prescriptions));

ANALYZE;

SELECT 'customers' AS table_name, count(*) FROM customers UNION ALL
SELECT 'orders',        count(*) FROM orders        UNION ALL
SELECT 'order_items',   count(*) FROM order_items   UNION ALL
SELECT 'prescriptions', count(*) FROM prescriptions UNION ALL
SELECT 'inventory',     count(*) FROM inventory;
