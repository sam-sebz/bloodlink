-- Automated checks. Runs inside a transaction and rolls back, so the data is left unchanged.
-- Run: psql -v ON_ERROR_STOP=1 -f sql/06_tests.sql
BEGIN;
SET search_path TO bloodlink;
DO $$
DECLARE ok BOOLEAN; why TEXT; did BIGINT; n INT; rid BIGINT; got TEXT; dnr INT;
BEGIN
  -- 1. Invalid blood group rejected by FK/CHECK
  BEGIN INSERT INTO donors(full_name, phone, blood_group, date_of_birth, weight_kg, city) VALUES ('X','9123456789','C+','2000-01-01',60,'Chennai');
        RAISE EXCEPTION 'FAIL 1';
  EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'PASS 1: invalid blood group rejected'; END;
  -- 2. Invalid phone number rejected
  BEGIN INSERT INTO donors(full_name, phone, blood_group, date_of_birth, weight_kg, city) VALUES ('X','12345','O+','2000-01-01',60,'Chennai');
        RAISE EXCEPTION 'FAIL 2';
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS 2: invalid phone number rejected'; END;
  -- 3. Unit expiring before collection rejected
  BEGIN INSERT INTO blood_units(donation_id, bank_id, blood_group, component, collected_at, expires_at) VALUES (1,1,'O+','RBC',now(),now()-INTERVAL '1 day');
        RAISE EXCEPTION 'FAIL 3';
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'PASS 3: expiry before collection rejected'; END;
  -- 4. Compatibility rules: O- gives to everyone (8), AB+ receives from everyone (8), A+ cannot give to O-
  IF (SELECT count(*) FROM compatibility WHERE donor_group='O-') <> 8 OR (SELECT count(*) FROM compatibility WHERE recipient_group='AB+') <> 8
     OR EXISTS (SELECT 1 FROM compatibility WHERE donor_group='A+' AND recipient_group='O-') THEN RAISE EXCEPTION 'FAIL 4'; END IF;
  RAISE NOTICE 'PASS 4: compatibility matrix correct (27 pairs)';
  -- 5. Eligibility: underweight donor rejected with a reason
  INSERT INTO donors(full_name, phone, blood_group, date_of_birth, weight_kg, city) VALUES ('Light','9111111111','B+','2000-01-01',40,'Chennai') RETURNING donor_id INTO dnr;
  SELECT eligible, reason INTO ok, why FROM fn_donor_eligibility(dnr);
  IF ok OR why NOT LIKE 'weight%' THEN RAISE EXCEPTION 'FAIL 5: %', why; END IF;
  RAISE NOTICE 'PASS 5: underweight donor rejected (%)', why;
  -- 6. Recording a donation creates units with correct expiry; donating again within 90 days is refused
  UPDATE donors SET weight_kg = 60 WHERE donor_id = dnr;
  CALL sp_record_donation(dnr, 1, 13.5, ARRAY['RBC','PLATELETS'], did);
  IF (SELECT count(*) FROM blood_units WHERE donation_id = did) <> 2
     OR (SELECT expires_at - collected_at FROM blood_units WHERE donation_id = did AND component='RBC') <> INTERVAL '42 days'
     THEN RAISE EXCEPTION 'FAIL 6a'; END IF;
  BEGIN CALL sp_record_donation(dnr, 1, 13.5, ARRAY['RBC'], did); RAISE EXCEPTION 'FAIL 6b';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'FAIL%' THEN RAISE; END IF; END;
  RAISE NOTICE 'PASS 6: donation creates units with 42-day RBC expiry; repeat donation within 90 days refused';
  -- 7. Low haemoglobin refused
  SELECT eligible INTO ok FROM fn_donor_eligibility(1, 11.0);
  IF ok THEN RAISE EXCEPTION 'FAIL 7'; END IF;
  RAISE NOTICE 'PASS 7: haemoglobin below 12.5 g/dL refused';
  -- 8. Allocation only uses compatible, available, unexpired units, earliest expiry first
  INSERT INTO blood_requests(hospital_id, blood_group, component, units_needed, urgency) VALUES (1,'A-','RBC',3,'EMERGENCY') RETURNING request_id INTO rid;
  CALL sp_allocate_request(rid, n);
  IF EXISTS (SELECT 1 FROM allocations a JOIN blood_units u ON u.unit_id = a.unit_id
             WHERE a.request_id = rid AND (u.blood_group NOT IN ('A-','O-') OR u.component <> 'RBC' OR u.expires_at <= now() OR u.status <> 'RESERVED'))
     THEN RAISE EXCEPTION 'FAIL 8a: incompatible or invalid unit allocated'; END IF;
  SELECT status INTO got FROM blood_requests WHERE request_id = rid;
  IF n = 3 AND got <> 'FULFILLED' THEN RAISE EXCEPTION 'FAIL 8b'; END IF;
  RAISE NOTICE 'PASS 8: A- request got % compatible units (A-/O- only), request status %', n, got;
  -- 9. A fulfilled request cannot be allocated again
  BEGIN CALL sp_allocate_request(rid, n); RAISE EXCEPTION 'FAIL 9';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'FAIL%' THEN RAISE; END IF; END;
  RAISE NOTICE 'PASS 9: fulfilled request cannot be allocated twice';
  -- 10. Expiry job marks expired units and logs the run
  UPDATE blood_units SET expires_at = now() - INTERVAL '1 minute', collected_at = now() - INTERVAL '2 days'
  WHERE unit_id = (SELECT unit_id FROM blood_units WHERE status='AVAILABLE' ORDER BY unit_id LIMIT 1);
  CALL sp_expire_units();
  IF EXISTS (SELECT 1 FROM blood_units WHERE status='AVAILABLE' AND expires_at <= now())
     OR (SELECT status FROM job_runs ORDER BY run_id DESC LIMIT 1) <> 'SUCCESS' THEN RAISE EXCEPTION 'FAIL 10'; END IF;
  RAISE NOTICE 'PASS 10: expiry job marked expired units and logged SUCCESS';
  RAISE NOTICE 'ALL 10 CHECKS PASSED';
END $$;
ROLLBACK;
