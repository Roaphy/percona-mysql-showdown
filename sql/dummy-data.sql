-- Dummy data: 500 hosts, 20k chains, 2M backups, 6M jobs, 12M events.
-- MySQL has no generate_series, so a numbers table does the same job.
-- Usage: mysql -uroot -p xtra < dummy-data.sql
SET SESSION cte_max_recursion_depth = 1000000;
SET SESSION foreign_key_checks = 0;
SET SESSION unique_checks = 0;
SET SESSION sql_log_bin = 0;

DROP TABLE IF EXISTS nums;
CREATE TABLE nums (n INT NOT NULL PRIMARY KEY) ENGINE=InnoDB;
INSERT INTO nums (n)
SELECT d0.n + d1.n*10 + d2.n*100 + d3.n*1000 + d4.n*10000 + d5.n*100000 + 1
FROM (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
      UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) d0,
     (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
      UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) d1,
     (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
      UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) d2,
     (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
      UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) d3,
     (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
      UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) d4,
     (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
      UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) d5;

INSERT INTO app_users (email, role)
SELECT CONCAT('user', n, '@example.com'),
       ELT(1 + (n % 3), 'admin', 'operator', 'viewer')
FROM nums WHERE n <= 500;

INSERT INTO hosts (name, address, engine, version, created_at)
SELECT CONCAT('db-', n),
       CONCAT('10.20.', n DIV 250 + 1, '.', n % 250 + 1),
       IF(n % 4 = 0, 'postgres', 'mysql'),
       IF(n % 4 = 0, '18.7.1', '8.4.13'),
       NOW() - INTERVAL n DAY
FROM nums WHERE n <= 500;

-- One chain every 259 s: the 20k chains cover the last 60 days.
INSERT INTO chains (host_id, kind, base_lsn, started_at, finished_at, size_bytes, status)
SELECT 1 + (n % 500),
       IF(n % 60 = 0, 'full', 'incremental'),
       n * 8192 + 100000,
       NOW() - INTERVAL n * 259 SECOND,
       NOW() - INTERVAL n * 259 SECOND + INTERVAL 10 + (n % 90) SECOND,
       200000 + (n * 7919) % 1800000,
       CASE WHEN n % 97 = 0 THEN 'failed' WHEN n % 89 = 0 THEN 'running' ELSE 'ok' END
FROM nums WHERE n <= 20000;

-- 100 backups per chain.
INSERT INTO backups (chain_id, lsn, taken_at, duration_ms, size_bytes, compressed, status)
SELECT c.id,
       c.base_lsn + b.n,
       c.started_at + INTERVAL b.n * 37 SECOND,
       50 + (b.n * 13) % 4000,
       100000 + (b.n * 104729) % 900000,
       ELT(1 + (b.n % 3), 'none', 'zstd', 'lz4'),
       IF(b.n % 211 = 0, 'failed', 'ok')
FROM chains c JOIN nums b ON b.n <= 100;

-- Three jobs for each backup.
INSERT INTO backup_jobs (backup_id, step, started_at, duration_ms, exit_code)
SELECT b.id,
       ELT(j.n, 'stream', 'prepare', 'verify'),
       b.taken_at + INTERVAL j.n * 20 SECOND,
       20 + (b.id % 900),
       IF(j.n = 3 AND b.id % 211 = 0, 1, 0)
FROM backups b JOIN nums j ON j.n <= 3;

-- Two events for each job.
INSERT INTO job_events (job_id, at, level, message)
SELECT j.id,
       j.started_at + INTERVAL 1 SECOND,
       IF(e.n = 2 AND j.id % 173 = 0, 'error', 'info'),
       CONCAT('step ', j.step, ' event ', e.n)
FROM backup_jobs j JOIN nums e ON e.n <= 2;

DROP TABLE nums;

ANALYZE TABLE app_users, hosts, chains, backups, backup_jobs, job_events;

SELECT table_name,
       table_rows,
       ROUND((data_length + index_length) / 1024 / 1024) AS total_mb
FROM information_schema.tables
WHERE table_schema = 'xtra'
ORDER BY (data_length + index_length) DESC;
