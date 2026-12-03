#!/usr/bin/env bash
# One command: create DB, load schema + reference data + synthetic data, procedures, benchmark, checks, concurrency test.
# Requires PostgreSQL 14+ and Python 3. Set PGHOST/PGPORT/PGUSER/PGPASSWORD if not using defaults.
set -euo pipefail
cd "$(dirname "$0")/.."
export PGDATABASE="${PGDATABASE:-bloodlink}"
createdb "$PGDATABASE" 2>/dev/null || echo "database $PGDATABASE already exists, reusing it"
for f in sql/01_schema.sql sql/02_seed.sql sql/03_logic.sql; do
  echo ">> $f"; psql -X -q -v ON_ERROR_STOP=1 -f "$f" >/dev/null
done
echo ">> benchmark (before/after indexes)"; python3 scripts/benchmark.py
echo ">> automated checks";               psql -X -q -v ON_ERROR_STOP=1 -f sql/06_tests.sql
echo ">> concurrency test";               bash scripts/concurrency_test.sh
echo ">> wastage simulation";             python3 scripts/wastage_sim.py
echo "Done. Try: psql -f sql/05_health_check.sql   and   ./scripts/backup_restore.sh"
