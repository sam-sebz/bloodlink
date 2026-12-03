# BloodLink

A PostgreSQL database for a regional blood bank network: donors, donor eligibility, blood units with expiry, and hospital requests matched to compatible stock. It solves two real problems. Blood units are wasted when they expire on the shelf. And during emergencies, staff check stock across banks by phone, where two hospitals can be promised the same unit.

All data is **synthetic** (generated with `generate_series`), except the reference rules: ABO/Rh red-cell compatibility and typical shelf lives (RBC 42 days, platelets 5 days, plasma 365 days). Donor eligibility rules are simplified from India's national blood transfusion guidelines.

## What it covers

| Area | Where |
|---|---|
| 11-table relational schema: primary and foreign keys, CHECK, UNIQUE, a compatibility matrix | `sql/01_schema.sql` |
| Data: 20 banks, 100 hospitals, 50,000 donors, 150,000 donations, about 300,000 blood units | `sql/02_seed.sql` |
| `fn_donor_eligibility`: age 18-65, weight 45 kg+, haemoglobin 12.5 g/dL+, 90 days since last donation | `sql/03_logic.sql` |
| `sp_record_donation`: refuses ineligible donors, splits a donation into units with correct expiry | `sql/03_logic.sql` |
| `sp_allocate_request`: compatible units only, same-city first, earliest expiry first, safe under concurrency (`FOR UPDATE SKIP LOCKED` + `UNIQUE`) | `sql/03_logic.sql` |
| `sp_expire_units`: nightly batch job with a `job_runs` log | `sql/03_logic.sql` |
| Views: live stock per bank with units expiring in 3 days; donors eligible today | `sql/03_logic.sql` |
| Indexes: partial covering index, composite indexes | `sql/04_indexes.sql` |
| Health check: size, connections, long queries, dead rows, index usage, missed expiry job, low stock | `sql/05_health_check.sql` |
| 10 automated checks (constraints, eligibility, compatibility, allocation, expiry job); runs in a rolled-back transaction | `sql/06_tests.sql` |
| Benchmark, concurrency test, wastage simulation, backup and restore | `scripts/` |

## Results (measured on PostgreSQL 16, not estimated)

**Query tuning** (median of 7 `EXPLAIN ANALYZE` runs; plans in `benchmarks/results.md`):

| Query | Before | After | Speed-up |
|---|---:|---:|---:|
| Q1: find compatible units for a request | 18.95 ms | 0.09 ms | 210x |
| Q2: donor's last donation (eligibility) | 6.96 ms | 0.05 ms | 142x |
| Q3: O- donors in Chennai (emergency outreach) | 3.89 ms | 0.39 ms | 9.9x |

**Concurrency:** 40 emergency requests for scarce B- platelets (80 units wanted, 23 in stock), 20 at a time. Result: 23 units allocated, **0 double allocations**, 0 incompatible units, never over-allocated.

**Wastage (simulation, 365 days, averaged over 20 runs):** picking any unit from the shelf let 153 red-cell units a year expire unused (2.2% wastage). First-expiring-first-out, as the allocation procedure does, cut that to **0**, with the same units issued.

**Backup and restore:** `pg_dump` of the 75 MB database restored into a fresh database; 299,792 units and 50,000 donors matched.

Your timings will differ by machine; rerun `./scripts/setup.sh` and use your own numbers.

## Run it

```bash
# needs PostgreSQL 14+ and Python 3; set PGHOST/PGPORT/PGUSER/PGPASSWORD if needed
./scripts/setup.sh                        # create DB, load data, benchmark, checks, concurrency test, simulation
psql -d bloodlink -f sql/05_health_check.sql
PGDATABASE=bloodlink ./scripts/backup_restore.sh
```

## Design notes

- **Why index `(component, expires_at) INCLUDE (blood_group)` and not `(blood_group, component, expires_at)`?** The allocation query wants units of several compatible groups in expiry order. With blood group first, PostgreSQL must read every compatible group and sort them (18.95 ms). With expiry order first, it walks the index in expiry order and stops after a few matching units (0.09 ms). Column order matters.
- **Why `FOR UPDATE SKIP LOCKED`?** When two hospitals ask at the same moment, each transaction locks the units it picks and skips units another transaction has locked, so nobody waits and no unit is promised twice. `UNIQUE(unit_id)` on allocations is a second safety net.
- **Why a compatibility table instead of IF statements?** The rules live in data, so a query can JOIN on them and they can be checked (27 valid pairs).
- **Why `SET search_path` on every procedure?** Procedures always use their own schema, whatever the caller's settings. A missing search path broke the first concurrency run, and this fixed it.
- **Limitations:** synthetic data; eligibility rules simplified (for example, the female donation interval is longer in the real guidelines); single-city distance only, no maps.
