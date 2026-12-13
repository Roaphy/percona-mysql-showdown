#!/usr/bin/env bash
# Apply config/my.cnf.d/99-tuning.cnf and restart mysqld.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
install -o root -g root -m 0644 "$HERE/../config/my.cnf.d/99-tuning.cnf" /etc/my.cnf.d/99-tuning.cnf

# The Percona 8.4 template /etc/my.cnf has no !includedir line, so the file
# above would be ignored. Add it once.
if ! grep -q '^!includedir /etc/my.cnf.d' /etc/my.cnf; then
  printf '\n!includedir /etc/my.cnf.d\n' >> /etc/my.cnf
fi

systemctl restart mysqld
mysql -uroot -proot -N -e "SELECT CONCAT(VERSION(), ' buffer_pool=', @@innodb_buffer_pool_size/1024/1024, 'M',
  ' redo=', @@innodb_redo_log_capacity/1024/1024, 'M',
  ' io_capacity=', @@innodb_io_capacity,
  ' flush=', @@innodb_flush_log_at_trx_commit,
  ' max_conn=', @@max_connections)"
