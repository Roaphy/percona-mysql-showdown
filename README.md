# percona-mysql-showdown

[![MySQL](https://img.shields.io/badge/MySQL-8.4%20LTS-4479A1?logo=mysql&logoColor=white)](https://dev.mysql.com/doc/refman/8.4/en/)
[![Percona](https://img.shields.io/badge/Percona%20Server-8.4.13-0067B1)](https://docs.percona.com/percona-server/8.4/)
[![Platform](https://img.shields.io/badge/platform-Rocky%20Linux%209-FCC624?logo=linux&logoColor=black)](#the-machine)
[![sysbench](https://img.shields.io/badge/sysbench-1%2C432%20tps-success)](#sysbench)
[![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

Percona Server for MySQL 8.4 LTS on a Rocky Linux 9 VM: install, tuning for the
xtrachain workload, a dummy-data test, and the numbers it produced.

Everything here was run on the VM `xbm-db-stress` on 2026-12-13, after the box
was wiped clean of the earlier PostgreSQL test and the old MySQL data.

## At a glance

| What | Result |
| --- | --- |
| Engine | Percona Server 8.4.13-13 |
| Box | 4 vCPU, 8 GB RAM, one virtual disk |
| Test data | 2M backups, 6M jobs, 12M events — 1853 MB |
| Load time | 7 min 15 s |
| Read only | **1,432 tps / 22,920 qps** (sysbench, 8 threads) |
| Read/write | 452.78 tps / 9,056 qps, 17.66 ms average |
| UI read (query 1) | **15 ms**, cold |
| 30-day report (query 6) | 2.3 s |

## Contents

- [The machine](#the-machine)
- [Install](#install)
- [Tuning](#tuning)
- [Dummy data](#dummy-data)
- [Test results](#test-results)
- [sysbench](#sysbench)
- [Troubleshooting](#troubleshooting)
- [What to change for production](#what-to-change-for-production)
- [Files](#files)
- [Sources](#sources)
- [License](#license)

## The machine

| Item | Value |
| --- | --- |
| VM | `xbm-db-stress` (VMware Workstation, NAT) |
| OS | Rocky Linux 9.9 (Blue Onyx) |
| CPU | 4 vCPU |
| RAM | 8 GB (4 GB swap) |
| Disk | 55 GB single virtual disk, `/` |
| SELinux | permissive |
| Installed | `Percona Server (GPL), Release 13, Revision 58f70bbe`, version 8.4.13-13 |
| Data dir | `/var/lib/mysql` |
| Config | `/etc/my.cnf` plus `/etc/my.cnf.d/99-tuning.cnf` |
| Service | `mysqld` |

## Install

Follows <https://docs.percona.com/percona-server/8.4/yum-repo.html>:

```bash
dnf -y install https://repo.percona.com/yum/percona-release-latest.noarch.rpm
percona-release enable ps-84-lts release
dnf -y install percona-server-server
mysqld --initialize-insecure --user=mysql --datadir=/var/lib/mysql
systemctl enable --now mysqld
```

`install/install-percona-mysql84.sh` does the same with the changes this host
needed:

1. The telemetry repo must stay enabled. `percona-server-server` depends on
   `percona-telemetry-agent`, and that package only lives in the telemetry
   repo. Disabling it makes dnf fail with
   `nothing provides percona-telemetry-agent`.
2. The other Percona repos on this host return HTTP 499 from the mirror and
   would abort the transaction, so they are disabled for this install. The repo
   URLs were also switched from `http://` to `https://repo.percona.com`, and
   `/etc/dnf/dnf.conf` has `timeout=300`, `minrate=0`, `retries=10`.
3. The package does not create a data directory when it is missing, and it does
   not generate a temporary root password in that case. `--initialize-insecure`
   does both in one step. This is a lab server; a real one keeps the generated
   temporary password and runs `mysql_secure_installation`.

`install/tune.sh` installs the tuning file and, once, adds
`!includedir /etc/my.cnf.d` to `/etc/my.cnf`. The Percona 8.4 template has no
such line, so a file dropped in `my.cnf.d` is silently ignored without it. That
is the one thing that cost time on this box: the first restart came back with
the default 128 MB buffer pool.

## Tuning

The values are sized for **this app**: xtrachain is a small OLTP workload — a
web UI that reads and writes single rows (backup list, job log, restore point),
a scheduler that inserts a few rows every 15 minutes, and bursty backup jobs.
No warehouse, no long report. That is why the buffer pool is half of RAM, not
70–80%, and why the per-session buffers stay small.

Rows marked **(default)** keep the upstream MySQL 8.4 value. They are listed
because a reader should see them, and because a few explain the numbers
(`innodb_flush_log_at_trx_commit`, `sync_binlog`, `innodb_flush_neighbors`).
Every other row is a change from the default.

| Parameter | Value | Default | Why |
| --- | --- | --- | --- |
| `innodb_buffer_pool_size` | 4G | 128M | 50% of 8 GB. InnoDB caches data and index pages here; the OS keeps the rest. |
| `innodb_buffer_pool_instances` | 4 | 1 (auto on 4 vCPU) | 8.4 sizes this as `min((pool/128M)/2, ¼ of the CPUs)`, which is 1 here. Four is set on purpose: 1 GB per instance, less mutex contention. |
| `innodb_redo_log_capacity` | 2G | 100M | 8.4 replaces `innodb_log_file_size`; 2 GB rides out a backup burst without constant flushing. |
| `innodb_log_buffer_size` | 64M | 16M | Keeps a big transaction from spilling the log buffer to disk early. |
| `innodb_flush_log_at_trx_commit` | 1 **(default)** | 1 | A COMMIT is on disk before the client gets the ack. Correct for this app. |
| `sync_binlog` | 1 **(default)** | 1 | The binlog is as durable as the redo log. |
| `innodb_flush_method` | O_DIRECT **(default)** | O_DIRECT on Linux | 8.4 already defaults to O_DIRECT, so no double caching. Written out so it is visible. |
| `innodb_io_capacity` | 2000 | 10000 | 8.4 raised this default from 200 to 10000. A virtual disk cannot do 10000 background IOPS, so 2000 is set; raise it on real NVMe. |
| `innodb_io_capacity_max` | 4000 **(default)** | 2 × 2000 = 4000 | Follows from the `_capacity` value above, so it is the default for this setting. |
| `innodb_flush_neighbors` | 0 **(default)** | 0 | SSD: merging adjacent dirty pages only adds latency. Right, and already the default. |
| `innodb_read_io_threads` / `write_io_threads` | 4 / 4 **(default)** | 4 / 4 | One per vCPU. Already the default. |
| `max_connections` | 150 | 151 | Plenty for one UI plus jobs, with headroom for sysbench clients. |
| `thread_cache_size` | 16 | -1 (auto = 9 here) | Avoids thread creation churn on reconnect. |
| `table_open_cache` | 4000 **(default)** | 4000 | The schema is small; this removes metadata locks and reopens. |
| `table_definition_cache` | 2000 **(default)** | 2000 (auto) | The auto rule (400 + `table_open_cache`/2, capped at 2000) gives 2000 here. |
| `sort_buffer_size` / `join_buffer_size` | 2M / 1M | 256K / 256K | Per-session, so kept small: 150 × 3 MB worst case. |
| `tmp_table_size` / `max_heap_table_size` | 64M / 64M | 16M / 16M | The dashboard tiles use temporary tables; keep them in memory. |
| `innodb_lock_wait_timeout` | 10 | 50 | The UI should get an error in 10 s, not hang for 50 s. |
| `innodb_print_all_deadlocks` | ON | OFF | Every deadlock in the error log, not only the last one. |
| `character_set_server` / `collation_server` | utf8mb4 / utf8mb4_0900_ai_ci **(default)** | same | Full Unicode, the modern default collation. Already the default. |
| `slow_query_log` / `long_query_time` | ON / 1 | OFF / 10 | Every statement over 1 s, with `log_slow_extra` detail. |
| `binlog_expire_logs_seconds` | 604800 | 2592000 (30 days) | Seven days of binlog, enough for a replica or PITR window. |

Check the result:

```bash
mysql -uroot -p -e "select @@innodb_buffer_pool_size/1024/1024 as buffer_pool_mb,
@@innodb_redo_log_capacity/1024/1024 as redo_mb, @@max_connections, @@innodb_io_capacity"
```

## Dummy data

`sql/schema.sql` is a cut-down xtrachain model: `app_users`, `hosts`, `chains`,
`backups`, `backup_jobs`, `job_events`, InnoDB, with the indexes the UI needs.

`sql/dummy-data.sql` uses a numbers table, because MySQL has no
`generate_series`:

| Table | Rows | Size |
| --- | --- | --- |
| `app_users` | 500 | small |
| `hosts` | 500 | small |
| `chains` | 20,000 | 4 MB |
| `backups` | 2,000,000 | 281 MB |
| `backup_jobs` | 6,000,000 | 648 MB |
| `job_events` | 12,000,000 | 1507 MB |

Total: **1853 MB**. The whole load (schema, data, `ANALYZE`) took **7 min 15 s**.

```bash
mysql -uroot -p -e 'create database xtra'
mysql -uroot -p xtra < sql/schema.sql
mysql -uroot -p xtra < sql/dummy-data.sql
```

## Test results

`sql/test-queries.sql` runs six queries that look like the UI's reads, each with
`EXPLAIN ANALYZE`.

| Query | Time |
| --- | --- |
| 1. Newest backups for one host (30 days, 20 rows) | 15 ms |
| 2. Failed chains in the last week | 1.5 ms |
| 3. Restore point: nearest backup to a moment | 0.23 ms |
| 4. Error events for one job | 1.8 ms |
| 5. Write path: insert a job and an event | ok |
| 6. Size by engine over 30 days | 2319 ms |

Query 1 uses `chains_host_started` for the 40 chains of host 42 and
`backups_chain_taken` for each one. The first run is already fast because the
buffer pool holds the small indexes.

Query 6 is the slow one. MySQL reads all 2M rows of `backups` and does a
single-row primary-key lookup per row for `chains` and for `hosts`. There is no
parallel query in MySQL Community or Percona Server, so this is one thread for
the whole aggregate. A covering index on
`backups (taken_at, chain_id, size_bytes)` would cut it, and that is the first
index to add if this report is used often.

## sysbench

`bench/run-sysbench.sh` uses sysbench 1.0.20 from EPEL, 10 tables of 100k rows,
8 threads, 45 s:

| Run | TPS | Queries/s | Average latency | 95th percentile |
| --- | --- | --- | --- | --- |
| Read only (`oltp_read_only`) | 1,432 | 22,920 | 5.58 ms | 10.65 ms |
| Read/write (`oltp_read_write`) | 452.78 | 9,056 | 17.66 ms | 33.72 ms |

The read/write run is limited by durability: `innodb_flush_log_at_trx_commit
= 1` and `sync_binlog = 1` mean one fsync per commit on a single virtual disk.
That is the right setting for this app. For a bulk load, raise it for that
session only:

```sql
SET SESSION innodb_flush_log_at_trx_commit = 2;
SET SESSION sql_log_bin = 0;
```

## Troubleshooting

**The tuning values never take effect.** Percona's `/etc/my.cnf` has no
`!includedir /etc/my.cnf.d` line, so files in that directory are ignored. Add
the line and restart. Check with
`select @@innodb_buffer_pool_size/1024/1024`.

**dnf fails with `nothing provides percona-telemetry-agent`.** Keep the
telemetry repo enabled. `percona-server-server` depends on that package.

**`mysqld` starts, then the service stops with data directory errors.** Create
the directory and run `mysqld --initialize-insecure --user=mysql
--datadir=/var/lib/mysql`.

**dnf stops with HTTP 499.** The mirror drops plain HTTP. Switch the repo URLs
to `https://repo.percona.com` and raise `timeout` and `retries` in
`/etc/dnf/dnf.conf`.

**Writes are slow on this box.** That is `sync_binlog = 1` plus
`innodb_flush_log_at_trx_commit = 1` on one virtual disk: one fsync per commit.
It is the correct setting. Change it for a bulk load session only.

## What to change for production

- **RAM**: `innodb_buffer_pool_size` = 50–70% of real RAM. It is set for 8 GB
  here. On a dedicated server with no other engine, 60–70% is fine.
- **Connections**: MySQL allocates one thread and its buffers per connection. If
  the app opens more than ~50, add ProxySQL (`percona-proxysql`) or keep
  `max_connections` at 150 and watch `Threads_connected`.
- **I/O capacity**: check `innodb_io_capacity` against the real device. 2000 is
  a floor for a virtual disk; real NVMe can take the 10000 default.
- **Backups**: use XtraBackup 8.4 (`percona-xtrabackup-84`), not the 8.0 package
  that was on this host before. It matches 8.4 and stays consistent online.
- **Redo log on its own disk**: on a real server, put the redo log and the
  binlog on a separate volume from the data files.
- **Watch**: `performance_schema` is on; use `sys` schema views
  (`sys.statement_analysis`, `sys.innodb_buffer_stats_by_table`) and
  `SHOW ENGINE INNODB STATUS` for lock waits. The slow log is on at 1 s.

## Files

```
install/install-percona-mysql84.sh   install from the Percona repo
install/tune.sh                      apply the tuning file and restart
config/my.cnf.d/99-tuning.cnf        the settings
sql/schema.sql                       tables and indexes
sql/dummy-data.sql                   the generator
sql/test-queries.sql                 the six test queries
bench/run-sysbench.sh                sysbench runs
results/                             raw output from this VM
```

## Sources

- Install: <https://docs.percona.com/percona-server/8.4/yum-repo.html>
- Repositories: <https://docs.percona.com/percona-software-repositories/percona-release.html>
- `percona-release` commands and flags: <https://docs.percona.com/percona-software-repositories/percona-release.html>
- InnoDB startup options: <https://dev.mysql.com/doc/refman/8.4/en/innodb-parameters.html>
- Server system variables: <https://dev.mysql.com/doc/refman/8.4/en/server-system-variables.html>
- What is new in 8.4 (the InnoDB default changes): <https://dev.mysql.com/doc/refman/8.4/en/mysql-nutshell.html>

## License

MIT — see [LICENSE](LICENSE).

The numbers come from one lab VM with dummy data. Use them as a guide for the
shape of the workload, not as a guarantee for your hardware.

---

Part of a three-engine test on the same VM:
[PostgreSQL](https://github.com/Roaphy/percona-pg-showdown) ·
[MySQL](https://github.com/Roaphy/percona-mysql-showdown) ·
[MongoDB](https://github.com/Roaphy/percona-mongo-showdown)
