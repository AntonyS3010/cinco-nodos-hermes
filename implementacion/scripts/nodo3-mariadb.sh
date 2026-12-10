#!/usr/bin/env bash
# nodo3-mariadb.sh — MariaDB (solo local) + mysqld_exporter + permisos de opsbot. Ejecutar después de comun.sh.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Ejecuta como root"; exit 1; }
source /etc/nodo.env
ARCH="$(dpkg --print-architecture)"; MY_EXP_VER="0.15.1"
export DEBIAN_FRONTEND=noninteractive

echo "== 1/4 MariaDB solo en localhost"
apt-get install -y mariadb-server
cat > /etc/mysql/mariadb.conf.d/99-local.cnf <<'EOT'
[mysqld]
bind-address = 127.0.0.1
EOT
systemctl enable mariadb; systemctl restart mariadb

echo "== 2/4 Usuario de solo lectura para el exporter"
EXP_PASS="$(openssl rand -hex 16)"
mariadb <<EOT
CREATE USER IF NOT EXISTS 'exporter'@'localhost' IDENTIFIED BY '${EXP_PASS}' WITH MAX_USER_CONNECTIONS 3;
ALTER USER 'exporter'@'localhost' IDENTIFIED BY '${EXP_PASS}';
GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'exporter'@'localhost';
FLUSH PRIVILEGES;
EOT
install -d -m 750 -o root -g root /etc/mysqld_exporter
cat > /etc/mysqld_exporter/.my.cnf <<EOT
[client]
user=exporter
password=${EXP_PASS}
socket=/run/mysqld/mysqld.sock
EOT
chmod 640 /etc/mysqld_exporter/.my.cnf

echo "== 3/4 mysqld_exporter $MY_EXP_VER en ${VPC_IP}:9104"
id mysqld_exporter &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin mysqld_exporter
chgrp mysqld_exporter /etc/mysqld_exporter/.my.cnf /etc/mysqld_exporter
TMP="$(mktemp -d)"
curl -fsSL -o "$TMP/m.tgz" "https://github.com/prometheus/mysqld_exporter/releases/download/v${MY_EXP_VER}/mysqld_exporter-${MY_EXP_VER}.linux-${ARCH}.tar.gz"
tar xzf "$TMP/m.tgz" -C "$TMP"
install -m 0755 "$TMP/mysqld_exporter-${MY_EXP_VER}.linux-${ARCH}/mysqld_exporter" /usr/local/bin/mysqld_exporter
rm -rf "$TMP"
cat > /etc/systemd/system/mysqld_exporter.service <<EOT
[Unit]
Description=Prometheus mysqld_exporter
After=network-online.target mariadb.service
[Service]
User=mysqld_exporter
ExecStart=/usr/local/bin/mysqld_exporter --config.my-cnf=/etc/mysqld_exporter/.my.cnf --web.listen-address=${VPC_IP}:9104
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOT
systemctl daemon-reload; systemctl enable --now mysqld_exporter

echo "== 4/4 Firewall y sudoers (el reinicio de la BD lo decide la politica de ops-mcp)"
ufw allow in on "$VPC_IFACE" from "$ADMIN_IP" to any port 9104 proto tcp comment 'mysqld_exporter'
cat > /etc/sudoers.d/opsbot <<'EOT'
opsbot ALL=(root) NOPASSWD: /usr/bin/systemctl status mariadb, /usr/bin/systemctl is-active mariadb, /usr/bin/systemctl restart mariadb, /usr/bin/df -h /var/lib/mysql
EOT
chmod 440 /etc/sudoers.d/opsbot; visudo -cf /etc/sudoers.d/opsbot
echo "Listo. curl -s ${VPC_IP}:9104/metrics | grep '^mysql_up'"
