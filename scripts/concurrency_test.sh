#!/usr/bin/env bash
# Concurrency test: many hospitals request scarce B- platelets at the same moment.
# Demand is deliberately higher than supply. Passes if no unit is ever given to two requests,
# every allocated unit is compatible, and allocations never exceed the stock that existed.
set -euo pipefail
REQUESTS="${REQUESTS:-40}"; PARALLEL="${PARALLEL:-20}"
Q() { psql -X -q -At -v ON_ERROR_STOP=1 -c "$1"; }
SUPPLY=$(Q "SELECT count(*) FROM bloodlink.blood_units WHERE status='AVAILABLE' AND component='PLATELETS' AND expires_at > now() AND blood_group IN ('B-','O-')")
IDS=$(Q "INSERT INTO bloodlink.blood_requests(hospital_id, blood_group, component, units_needed, urgency)
         SELECT 1 + g % 100, 'B-', 'PLATELETS', 2, 'EMERGENCY' FROM generate_series(1, $REQUESTS) g RETURNING request_id")
echo "supply of compatible platelets: $SUPPLY units | demand: $REQUESTS requests x 2 units, $PARALLEL at a time"
START=$(date +%s%N)
echo "$IDS" | xargs -P "$PARALLEL" -I{} psql -X -q -o /dev/null -v ON_ERROR_STOP=1 -c "CALL bloodlink.sp_allocate_request({}, 0)"
END=$(date +%s%N)
MIN_ID=$(echo "$IDS" | head -1); MAX_ID=$(echo "$IDS" | tail -1)
read ALLOC DISTINCT BAD <<<"$(Q "SELECT count(*), count(DISTINCT a.unit_id),
       count(*) FILTER (WHERE u.blood_group NOT IN ('B-','O-') OR u.component <> 'PLATELETS' OR u.status <> 'RESERVED')
  FROM bloodlink.allocations a JOIN bloodlink.blood_units u ON u.unit_id = a.unit_id
  WHERE a.request_id BETWEEN $MIN_ID AND $MAX_ID" | tr '|' ' ')"
echo "allocated: $ALLOC units ($DISTINCT distinct), invalid allocations: $BAD, time: $(( (END-START)/1000000 )) ms"
Q "SELECT status, count(*) FROM bloodlink.blood_requests WHERE request_id BETWEEN $MIN_ID AND $MAX_ID GROUP BY status ORDER BY status"
if [ "$ALLOC" = "$DISTINCT" ] && [ "$BAD" = "0" ] && [ "$ALLOC" -le "$SUPPLY" ]; then echo "PASS: no double allocation, all units compatible, never over-allocated"; else echo "FAIL"; exit 1; fi
