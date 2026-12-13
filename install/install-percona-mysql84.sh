#!/usr/bin/env bash
# Install Percona Server for MySQL 8.4 LTS on RHEL 9 / Rocky Linux 9.
# Steps follow https://docs.percona.com/percona-server/8.4/yum-repo.html
set -euo pipefail

# 1. Repository
if ! rpm -q percona-release >/dev/null 2>&1; then
  dnf -y install https://repo.percona.com/yum/percona-release-latest.noarch.rpm
fi
percona-release enable ps-84-lts release

# 2. Server. The telemetry repo must stay enabled: percona-server-server needs
#    percona-telemetry-agent from it. The other repos on this host are flaky
#    (HTTP 499 from the mirror) and are not needed here.
dnf -y --disablerepo=pdps-84-lts-release-x86_64 --disablerepo=prel-release-noarch \
       --disablerepo=ppg-18-release-x86_64 --disablerepo=ppg-18-release-noarch \
       install percona-server-server

# 3. First start. If the data dir is empty, initialise it without a temp
#    password (a lab server, not production).
if [ ! -d /var/lib/mysql/mysql ]; then
  rm -rf /var/lib/mysql/*
  mysqld --initialize-insecure --user=mysql --datadir=/var/lib/mysql
fi
systemctl enable --now mysqld

# 4. Root password and the test database
mysql -uroot -e "ALTER USER 'root'@'localhost' IDENTIFIED BY 'root';" 2>/dev/null || true
mysql -uroot -proot -e "CREATE DATABASE IF NOT EXISTS xtra;"

mysql -uroot -proot -e "SELECT VERSION() AS version;"
systemctl is-active mysqld
