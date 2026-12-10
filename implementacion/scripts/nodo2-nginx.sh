#!/usr/bin/env bash
# nodo2-nginx.sh — NGINX + nginx-prometheus-exporter + permisos de opsbot. Ejecutar después de comun.sh.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Ejecuta como root"; exit 1; }
source /etc/nodo.env
ARCH="$(dpkg --print-architecture)"; NGX_EXP_VER="1.3.0"
export DEBIAN_FRONTEND=noninteractive

echo "== 1/4 NGINX + stub_status solo local (127.0.0.1:8081)"
apt-get install -y nginx
cat > /etc/nginx/conf.d/status.conf <<'EOT'
server {
    listen 127.0.0.1:8081;
    location /stub_status { stub_status; allow 127.0.0.1; deny all; }
}
EOT
echo "<!doctype html><meta charset=utf-8><title>$(hostname)</title><h1>$(hostname)</h1><p>NGINX operativo · Nodo 2 de 5</p>" > /var/www/html/index.nginx-debian.html
nginx -t; systemctl enable nginx; systemctl restart nginx

echo "== 2/4 nginx-prometheus-exporter $NGX_EXP_VER en ${VPC_IP}:9113"
id nginx_exporter &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin nginx_exporter
TMP="$(mktemp -d)"
curl -fsSL -o "$TMP/n.tgz" "https://github.com/nginx/nginx-prometheus-exporter/releases/download/v${NGX_EXP_VER}/nginx-prometheus-exporter_${NGX_EXP_VER}_linux_${ARCH}.tar.gz"
tar xzf "$TMP/n.tgz" -C "$TMP"
install -m 0755 "$TMP/nginx-prometheus-exporter" /usr/local/bin/nginx-prometheus-exporter
rm -rf "$TMP"
cat > /etc/systemd/system/nginx_exporter.service <<EOT
[Unit]
Description=Prometheus nginx exporter
After=network-online.target nginx.service
[Service]
User=nginx_exporter
ExecStart=/usr/local/bin/nginx-prometheus-exporter --nginx.scrape-uri=http://127.0.0.1:8081/stub_status --web.listen-address=${VPC_IP}:9113
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOT
systemctl daemon-reload; systemctl enable --now nginx_exporter

echo "== 3/4 Firewall"
ufw allow 80/tcp comment 'HTTP publico'; ufw allow 443/tcp comment 'HTTPS publico'
ufw allow in on "$VPC_IFACE" from "$ADMIN_IP" to any port 9113 proto tcp comment 'nginx exporter'

echo "== 4/4 sudoers"
cat > /etc/sudoers.d/opsbot <<'EOT'
opsbot ALL=(root) NOPASSWD: /usr/bin/systemctl status nginx, /usr/bin/systemctl is-active nginx, /usr/bin/systemctl restart nginx, /usr/bin/systemctl reload nginx, /usr/sbin/nginx -t
EOT
chmod 440 /etc/sudoers.d/opsbot; visudo -cf /etc/sudoers.d/opsbot
echo "Listo. curl -s ${VPC_IP}:9113/metrics | grep '^nginx_up'"
