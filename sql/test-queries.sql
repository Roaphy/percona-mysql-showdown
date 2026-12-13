-- Test queries. They look like the reads the xtrachain UI runs.
-- Run with: mysql -uroot -p xtra < sql/test-queries.sql
SET SESSION cte_max_recursion_depth = 1000000;

-- 1. Newest backups for one host (UI list page).
EXPLAIN ANALYZE
SELECT b.id, b.taken_at, b.size_bytes, b.status
FROM backups b
JOIN chains c ON c.id = b.chain_id
WHERE c.host_id = 42 AND b.taken_at > NOW() - INTERVAL 30 DAY
ORDER BY b.taken_at DESC
LIMIT 20;

-- 2. Failed chains in the last week (dashboard tile).
EXPLAIN ANALYZE
SELECT COUNT(*) AS n, host_id
FROM chains
WHERE status = 'failed' AND started_at > NOW() - INTERVAL 7 DAY
GROUP BY host_id
ORDER BY n DESC
LIMIT 10;

-- 3. Restore-point search: nearest backup to a moment in time.
EXPLAIN ANALYZE
SELECT b.id, b.lsn, b.taken_at
FROM backups b
JOIN chains c ON c.id = b.chain_id
WHERE c.id = 7777 AND b.taken_at <= NOW() - INTERVAL 3 DAY
ORDER BY b.taken_at DESC
LIMIT 1;

-- 4. Error events for a job (job log panel).
EXPLAIN ANALYZE
SELECT e.at, e.message
FROM job_events e
JOIN backup_jobs j ON j.id = e.job_id
WHERE j.backup_id = 123456 AND e.level = 'error'
ORDER BY e.at;

-- 5. Write path: the scheduler adds a job and an event.
START TRANSACTION;
INSERT INTO backup_jobs (backup_id, step, started_at, duration_ms, exit_code)
VALUES (123456, 'ship', NOW(), 10, 0);
SET @job = LAST_INSERT_ID();
INSERT INTO job_events (job_id, at, level, message)
VALUES (@job, NOW(), 'info', 'shipped');
COMMIT;

-- 6. Size report by engine over 30 days.
EXPLAIN ANALYZE
SELECT h.engine, ROUND(SUM(b.size_bytes) / 1024 / 1024) AS total_mb, COUNT(*) AS backups
FROM backups b
JOIN chains c ON c.id = b.chain_id
JOIN hosts h  ON h.id = c.host_id
WHERE b.taken_at > NOW() - INTERVAL 30 DAY
GROUP BY h.engine;
