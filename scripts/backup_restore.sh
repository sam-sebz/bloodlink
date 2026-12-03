#!/usr/bin/env bash
# Back up the database with pg_dump, restore it into a fresh database, and verify row counts match.
set -euo pipefail
SRC="${PGDATABASE:-bloodlink}"; DST="${SRC}_restore_check"; FILE="backup_$(date +%Y%m%d_%H%M%S).dump"
pg_dump -Fc -d "$SRC" -f "$FILE"
dropdb --if-exists "$DST"; createdb "$DST"
pg_restore -d "$DST" "$FILE"
COUNT_SQL="SELECT (SELECT count(*) FROM bloodlink.blood_units) || ',' || (SELECT count(*) FROM bloodlink.donors)"
A=$(psql -X -At -d "$SRC" -c "$COUNT_SQL"); B=$(psql -X -At -d "$DST" -c "$COUNT_SQL")
echo "backup file: $FILE ($(du -h "$FILE" | cut -f1))"; echo "source rows (blood_units,donors):   $A"; echo "restored rows (blood_units,donors): $B"
[ "$A" = "$B" ] && echo "RESTORE VERIFIED" || { echo "MISMATCH"; exit 1; }
dropdb "$DST"
