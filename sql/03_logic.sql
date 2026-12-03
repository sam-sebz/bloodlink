SET search_path TO bloodlink;

-- Donor eligibility (simplified from India's national blood transfusion guidelines):
-- age 18-65, weight >= 45 kg, haemoglobin >= 12.5 g/dL, at least 90 days since the last donation.
CREATE OR REPLACE FUNCTION fn_donor_eligibility(p_donor_id INT, p_hb NUMERIC DEFAULT 13.0)
RETURNS TABLE(eligible BOOLEAN, reason TEXT) LANGUAGE plpgsql STABLE SET search_path = bloodlink AS $$
DECLARE d donors%ROWTYPE; last_don TIMESTAMPTZ; age INT;
BEGIN
    SELECT * INTO d FROM donors WHERE donor_id = p_donor_id;
    IF NOT FOUND THEN RETURN QUERY SELECT false, 'donor not found'; RETURN; END IF;
    age := date_part('year', age(current_date, d.date_of_birth));
    SELECT max(donated_at) INTO last_don FROM donations WHERE donor_id = p_donor_id;
    IF age < 18 OR age > 65 THEN RETURN QUERY SELECT false, format('age %s outside 18-65', age);
    ELSIF d.weight_kg < 45 THEN RETURN QUERY SELECT false, format('weight %s kg below 45 kg', d.weight_kg);
    ELSIF p_hb < 12.5 THEN RETURN QUERY SELECT false, format('haemoglobin %s below 12.5 g/dL', p_hb);
    ELSIF last_don IS NOT NULL AND last_don > now() - INTERVAL '90 days' THEN
        RETURN QUERY SELECT false, format('last donated %s days ago (minimum 90)', (current_date - last_don::date));
    ELSE RETURN QUERY SELECT true, 'eligible';
    END IF;
END $$;

-- Record a donation: rejects ineligible donors, then creates the component units with correct expiry dates
CREATE OR REPLACE PROCEDURE sp_record_donation(p_donor_id INT, p_bank_id INT, p_hb NUMERIC,
                                               p_components TEXT[] DEFAULT ARRAY['RBC','PLASMA'],
                                               INOUT p_donation_id BIGINT DEFAULT NULL)
LANGUAGE plpgsql SET search_path = bloodlink AS $$
DECLARE ok BOOLEAN; why TEXT;
BEGIN
    SELECT eligible, reason INTO ok, why FROM fn_donor_eligibility(p_donor_id, p_hb);
    IF NOT ok THEN RAISE EXCEPTION 'Donor % not eligible: %', p_donor_id, why; END IF;
    INSERT INTO donations(donor_id, bank_id, donated_at, hb_g_dl) VALUES (p_donor_id, p_bank_id, now(), p_hb)
    RETURNING donation_id INTO p_donation_id;
    INSERT INTO blood_units(donation_id, bank_id, blood_group, component, collected_at, expires_at)
    SELECT p_donation_id, p_bank_id, dn.blood_group, c.code, now(), now() + c.shelf_life
    FROM donors dn JOIN components c ON c.code = ANY(p_components)
    WHERE dn.donor_id = p_donor_id;
END $$;

-- Allocate units to a hospital request:
--  * only compatible, unexpired, available units
--  * same-city banks first, then earliest expiry first (first-expiring, first-out) to cut wastage
--  * FOR UPDATE SKIP LOCKED + UNIQUE(unit_id) so two concurrent requests can never take the same unit
CREATE OR REPLACE PROCEDURE sp_allocate_request(p_request_id BIGINT, INOUT p_allocated INT DEFAULT 0)
LANGUAGE plpgsql SET search_path = bloodlink AS $$
DECLARE r blood_requests%ROWTYPE; h_city TEXT;
BEGIN
    SELECT * INTO r FROM blood_requests WHERE request_id = p_request_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Request % not found', p_request_id; END IF;
    IF r.status IN ('FULFILLED','CANCELLED') THEN RAISE EXCEPTION 'Request % is already %', p_request_id, r.status; END IF;
    SELECT city INTO h_city FROM hospitals WHERE hospital_id = r.hospital_id;

    WITH picked AS (
        SELECT u.unit_id
        FROM blood_units u
        JOIN compatibility c ON c.donor_group = u.blood_group AND c.recipient_group = r.blood_group
        JOIN blood_banks b ON b.bank_id = u.bank_id
        WHERE u.status = 'AVAILABLE' AND u.component = r.component AND u.expires_at > now()
        ORDER BY (b.city = h_city) DESC, u.expires_at
        LIMIT r.units_needed - (SELECT count(*) FROM allocations WHERE request_id = r.request_id)
        FOR UPDATE OF u SKIP LOCKED
    ), marked AS (
        UPDATE blood_units u SET status = 'RESERVED' FROM picked WHERE u.unit_id = picked.unit_id RETURNING u.unit_id
    )
    INSERT INTO allocations(request_id, unit_id) SELECT p_request_id, unit_id FROM marked;
    GET DIAGNOSTICS p_allocated = ROW_COUNT;

    UPDATE blood_requests SET status = CASE
        WHEN (SELECT count(*) FROM allocations WHERE request_id = r.request_id) >= r.units_needed THEN 'FULFILLED'
        WHEN (SELECT count(*) FROM allocations WHERE request_id = r.request_id) > 0 THEN 'PARTIAL'
        ELSE 'PENDING' END
    WHERE request_id = r.request_id;
END $$;

-- Nightly batch job: mark expired units, logged in job_runs
CREATE OR REPLACE PROCEDURE sp_expire_units()
LANGUAGE plpgsql SET search_path = bloodlink AS $$
DECLARE rid BIGINT; n INT;
BEGIN
    INSERT INTO job_runs(job_name) VALUES ('expire_units') RETURNING run_id INTO rid;
    UPDATE blood_units SET status = 'EXPIRED' WHERE status = 'AVAILABLE' AND expires_at <= now();
    GET DIAGNOSTICS n = ROW_COUNT;
    UPDATE job_runs SET finished_at = now(), rows_affected = n, status = 'SUCCESS' WHERE run_id = rid;
END $$;

-- Live stock per bank, group and component, with units expiring within 3 days
CREATE OR REPLACE VIEW v_stock_summary AS
SELECT b.city, b.name AS bank, u.blood_group, u.component,
       count(*) AS available_units,
       count(*) FILTER (WHERE u.expires_at < now() + INTERVAL '3 days') AS expiring_in_3_days
FROM blood_units u JOIN blood_banks b ON b.bank_id = u.bank_id
WHERE u.status = 'AVAILABLE' AND u.expires_at > now()
GROUP BY b.city, b.name, u.blood_group, u.component;

-- Donors eligible to donate today (for donation-camp outreach)
CREATE OR REPLACE VIEW v_eligible_donors AS
SELECT d.donor_id, d.full_name, d.phone, d.blood_group, d.city, max(dn.donated_at) AS last_donation
FROM donors d LEFT JOIN donations dn ON dn.donor_id = d.donor_id
WHERE d.weight_kg >= 45
  AND d.date_of_birth BETWEEN current_date - INTERVAL '65 years' AND current_date - INTERVAL '18 years'
GROUP BY d.donor_id
HAVING max(dn.donated_at) IS NULL OR max(dn.donated_at) <= now() - INTERVAL '90 days';
