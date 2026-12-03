-- Reference data (real rules) + synthetic demo data (clearly synthetic)
SET search_path TO bloodlink;
SELECT setseed(0.7);

INSERT INTO blood_groups VALUES ('O-'),('O+'),('A-'),('A+'),('B-'),('B+'),('AB-'),('AB+');
-- Standard ABO/Rh red-cell compatibility
INSERT INTO compatibility(donor_group, recipient_group)
SELECT d.code, r.code FROM blood_groups d, blood_groups r
WHERE (replace(replace(d.code,'+',''),'-','') = 'O'
       OR replace(replace(d.code,'+',''),'-','') = replace(replace(r.code,'+',''),'-','')
       OR replace(replace(r.code,'+',''),'-','') = 'AB')
  AND (right(d.code,1) = '-' OR right(r.code,1) = '+');
-- Typical shelf lives
INSERT INTO components VALUES ('RBC','42 days'),('PLATELETS','5 days'),('PLASMA','365 days');

INSERT INTO blood_banks(name, city)
SELECT 'Blood Bank ' || g, (ARRAY['Chennai','Coimbatore','Madurai','Tiruchirappalli','Salem'])[1 + g % 5]
FROM generate_series(1, 20) g;
INSERT INTO hospitals(name, city)
SELECT 'Hospital ' || g, (ARRAY['Chennai','Coimbatore','Madurai','Tiruchirappalli','Salem'])[1 + g % 5]
FROM generate_series(1, 100) g;

-- 50,000 donors with a realistic blood-group mix for India (approx.)
INSERT INTO donors(full_name, phone, blood_group, date_of_birth, weight_kg, city)
SELECT 'Donor ' || g, (9000000000 + g)::text,
       CASE WHEN r < 0.36 THEN 'B+' WHEN r < 0.65 THEN 'O+' WHEN r < 0.87 THEN 'A+' WHEN r < 0.94 THEN 'AB+'
            WHEN r < 0.96 THEN 'B-' WHEN r < 0.98 THEN 'O-' WHEN r < 0.99 THEN 'A-' ELSE 'AB-' END,
       DATE '1960-01-01' + floor(random() * 16000)::int,
       round((40 + random() * 50)::numeric, 1),
       (ARRAY['Chennai','Coimbatore','Madurai','Tiruchirappalli','Salem'])[1 + g % 5]
FROM (SELECT g, random() AS r FROM generate_series(1, 50000) g) s;

-- 150,000 past donations over two years
INSERT INTO donations(donor_id, bank_id, donated_at, hb_g_dl)
SELECT 1 + floor(random() * 50000)::int, 1 + floor(random() * 20)::int,
       now() - random() * INTERVAL '730 days', round((12.5 + random() * 4)::numeric, 1)
FROM generate_series(1, 150000);

-- Each donation is split into components
INSERT INTO blood_units(donation_id, bank_id, blood_group, component, collected_at, expires_at, status)
SELECT d.donation_id, d.bank_id, dn.blood_group, c.code, d.donated_at, d.donated_at + c.shelf_life,
       CASE WHEN d.donated_at + c.shelf_life < now() THEN (ARRAY['ISSUED','ISSUED','EXPIRED'])[1 + floor(random()*3)::int]
            ELSE 'AVAILABLE' END
FROM donations d JOIN donors dn ON dn.donor_id = d.donor_id
CROSS JOIN components c
WHERE c.code = 'RBC' OR abs(hashtext(d.donation_id::text || c.code)) % 2 = 0;  -- about half of donations also yield platelets / plasma
ANALYZE;
