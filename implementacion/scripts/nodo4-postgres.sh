#!/usr/bin/env bash
# nodo4-postgres.sh — PostgreSQL 16 en Docker (solo local) + postgres_exporter. Ejecutar después de comun.sh.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Ejecuta como root"; exit 1; }
source /etc/nodo.env
ARCH="$(dpkg --print-architecture)"; PG_EXP_VER="0.15.0"
export DEBIAN_FRONTEND=noninteractive

echo "== 1/4 Docker"
apt-get install -y docker.io
systemctl enable --now docker

echo "== 2/4 Contenedor postgres:16 (127.0.0.1:5432, volumen persistente)"
install -d -m 700 /etc/postgres-demo
[ -f /etc/postgres-demo/pg.pass ] || { openssl rand -hex 16 > /etc/postgres-demo/pg.pass; chmod 600 /etc/postgres-demo/pg.pass; }
PG_PASS="$(cat /etc/postgres-demo/pg.pass)"
docker volume create pgdata >/dev/null
docker rm -f postgres 2>/dev/null || true
docker run -d --name postgres --restart unless-stopped \
  -e POSTGRES_PASSWORD="$PG_PASS" -e POSTGRES_DB=demo \
  -v pgdata:/var/lib/postgresql/data \
  -p 127.0.0.1:5432:5432 \
  --log-opt max-size=10m --log-opt max-file=3 \
  postgres:16
echo "Esperando a PostgreSQL..."
for i in $(seq 1 30); do docker exec postgres pg_isready -U postgres &>/dev/null && break; sleep 2; done

echo "== 3/4 postgres_exporter $PG_EXP_VER en ${VPC_IP}:9187"
id postgres_exporter &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin postgres_exporter
TMP="$(mktemp -d)"
curl -fsSL -o "$TMP/p.tgz" "https://github.com/prometheus-community/postgres_exporter/releases/download/v${PG_EXP_VER}/postgres_exporter-${PG_EXP_VER}.linux-${ARCH}.tar.gz"
tar xzf "$TMP/p.tgz" -C "$TMP"
install -m 0755 "$TMP/postgres_exporter-${PG_EXP_VER}.linux-${ARCH}/postgres_exporter" /usr/local/bin/postgres_exporter
rm -rf "$TMP"
cat > /etc/postgres-demo/exporter.env <<EOT
DATA_SOURCE_NAME=postgresql://postgres:${PG_PASS}@127.0.0.1:5432/demo?sslmode=disable
EOT
chgrp postgres_exporter /etc/postgres-demo /etc/postgres-demo/exporter.env
chmod 750 /etc/postgres-demo; chmod 640 /etc/postgres-demo/exporter.env
cat > /etc/systemd/system/postgres_exporter.service <<EOT
[Unit]
Description=Prometheus postgres_exporter
After=docker.service
[Service]
User=postgres_exporter
EnvironmentFile=/etc/postgres-demo/exporter.env
ExecStart=/usr/local/bin/postgres_exporter --web.listen-address=${VPC_IP}:9187
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOT
systemctl daemon-reload; systemctl enable --now postgres_exporter

echo "== 4/4 Firewall y sudoers"
ufw allow in on "$VPC_IFACE" from "$ADMIN_IP" to any port 9187 proto tcp comment 'postgres_exporter'
cat > /etc/sudoers.d/opsbot <<'EOT'
opsbot ALL=(root) NOPASSWD: /usr/bin/docker ps *, /usr/bin/docker inspect postgres, /usr/bin/docker logs --tail 200 postgres, /usr/bin/docker start postgres, /usr/bin/docker restart postgres, /usr/bin/df -h /var/lib/docker
EOT
chmod 440 /etc/sudoers.d/opsbot; visudo -cf /etc/sudoers.d/opsbot
echo "Listo. curl -s ${VPC_IP}:9187/metrics | grep '^pg_up'"
