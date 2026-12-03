-- Routine database health check
SET search_path TO bloodlink;
SELECT 'database size' AS check, pg_size_pretty(pg_database_size(current_database())) AS value
UNION ALL SELECT 'connections', count(*)::text FROM pg_stat_activity
UNION ALL SELECT 'long-running queries (>5 min)', count(*)::text FROM pg_stat_activity
          WHERE state = 'active' AND now() - query_start > INTERVAL '5 minutes';
-- Table sizes and dead rows (need VACUUM?)
SELECT relname AS table, n_live_tup AS live_rows, n_dead_tup AS dead_rows,
       pg_size_pretty(pg_total_relation_size(relid)) AS total_size
FROM pg_stat_user_tables WHERE schemaname = 'bloodlink' ORDER BY pg_total_relation_size(relid) DESC;
-- Indexes and how often they are used
SELECT indexrelname AS index, idx_scan AS times_used, pg_size_pretty(pg_relation_size(indexrelid)) AS size
FROM pg_stat_user_indexes WHERE schemaname = 'bloodlink' ORDER BY idx_scan DESC;
-- Blood-bank specific checks: expiry job, recent job runs, low stock (under 50 units)
SELECT count(*) AS units_past_expiry_still_available  -- should be 0; if not, the expiry job missed a run
FROM blood_units WHERE status = 'AVAILABLE' AND expires_at <= now();
SELECT job_name, status, started_at, rows_affected FROM job_runs ORDER BY run_id DESC LIMIT 5;
SELECT blood_group, component, sum(available_units) AS available, sum(expiring_in_3_days) AS expiring_soon
FROM v_stock_summary GROUP BY blood_group, component HAVING sum(available_units) < 50 ORDER BY available;
