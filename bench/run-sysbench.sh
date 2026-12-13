#!/usr/bin/env bash
# sysbench against the tuned server: prepare, read-only, read/write, cleanup.
# Usage: THREADS=8 TIME=45 ./bench/run-sysbench.sh
set -euo pipefail
THREADS=${THREADS:-8}
TIME=${TIME:-45}
TABLES=${TABLES:-10}
SIZE=${SIZE:-100000}
OUT=${OUT:-/tmp/sysbench-results}
CONN=(--mysql-host=127.0.0.1 --mysql-port=3306 --mysql-user=root --mysql-password=root)
mkdir -p "$OUT"

mysql -uroot -proot -e 'DROP DATABASE IF EXISTS sbtest; CREATE DATABASE sbtest'

sysbench oltp_read_only "${CONN[@]}" --mysql-db=sbtest \
  --tables="$TABLES" --table-size="$SIZE" prepare >/dev/null

{
  echo "threads=$THREADS time=${TIME}s tables=$TABLES table_size=$SIZE"
  echo "== read only =="
  sysbench oltp_read_only "${CONN[@]}" --mysql-db=sbtest \
    --tables="$TABLES" --table-size="$SIZE" --threads="$THREADS" --time="$TIME" run
  echo "== read/write =="
  sysbench oltp_read_write "${CONN[@]}" --mysql-db=sbtest \
    --tables="$TABLES" --table-size="$SIZE" --threads="$THREADS" --time="$TIME" run
} 2>&1 | tee "$OUT/summary.txt"

sysbench oltp_read_only "${CONN[@]}" --mysql-db=sbtest cleanup >/dev/null
