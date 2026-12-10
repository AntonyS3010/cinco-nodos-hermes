#!/usr/bin/env bash
# nodo1-apache.sh — Apache2 + apache_exporter + permisos de opsbot. Ejecutar después de comun.sh.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Ejecuta como root"; exit 1; }
source /etc/nodo.env
ARCH="$(dpkg --print-architecture)"; APACHE_EXP_VER="1.0.10"
export DEBIAN_FRONTEND=noninteractive

echo "== 1/4 Apache2 + mod_status (solo local)"
apt-get install -y apache2
a2enmod status
systemctl enable apache2; systemctl restart apache2

echo "== 2/4 Página de la demo"
cat > /var/www/html/index.html <<EOT
<!doctype html><html lang="es"><head><meta charset="utf-8"><title>$(hostname) | Apache</title>
<style>body{font-family:sans-serif;background:#0f172a;color:#e2e8f0;display:grid;place-items:center;height:100vh;margin:0}h1{color:#f97316}</style></head>
<body><div style="text-align:center"><h1>$(hostname)</h1><p>Apache2 operativo · Nodo 1 de 5</p><small>Sistemas Operativos I · UPT</small></div></body></html>
EOT

echo "== 3/4 apache_exporter $APACHE_EXP_VER en ${VPC_IP}:9117"
id apache_exporter &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin apache_exporter
TMP="$(mktemp -d)"
curl -fsSL -o "$TMP/a.tgz" "https://github.com/Lusitaniae/apache_exporter/releases/download/v${APACHE_EXP_VER}/apache_exporter-${APACHE_EXP_VER}.linux-${ARCH}.tar.gz"
tar xzf "$TMP/a.tgz" -C "$TMP"
install -m 0755 "$TMP/apache_exporter-${APACHE_EXP_VER}.linux-${ARCH}/apache_exporter" /usr/local/bin/apache_exporter
rm -rf "$TMP"
cat > /etc/systemd/system/apache_exporter.service <<EOT
[Unit]
Description=Prometheus apache_exporter
After=network-online.target apache2.service
[Service]
User=apache_exporter
ExecStart=/usr/local/bin/apache_exporter --scrape_uri=http://127.0.0.1/server-status?auto --telemetry.address=${VPC_IP}:9117
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOT
systemctl daemon-reload; systemctl enable --now apache_exporter

echo "== 4/4 Firewall y sudoers"
ufw allow 80/tcp comment 'HTTP publico'; ufw allow 443/tcp comment 'HTTPS publico'
ufw allow in on "$VPC_IFACE" from "$ADMIN_IP" to any port 9117 proto tcp comment 'apache_exporter'
cat > /etc/sudoers.d/opsbot <<'EOT'
opsbot ALL=(root) NOPASSWD: /usr/bin/systemctl status apache2, /usr/bin/systemctl is-active apache2, /usr/bin/systemctl restart apache2, /usr/bin/systemctl reload apache2, /usr/sbin/apachectl configtest
EOT
chmod 440 /etc/sudoers.d/opsbot; visudo -cf /etc/sudoers.d/opsbot
echo "Listo. curl -s ${VPC_IP}:9117/metrics | grep '^apache_up'"
