#!/usr/bin/env bash
# nodo5-docker.sh — contenedores web-demo (nginx:alpine :8088 público) y cAdvisor (:8080 solo VPC). Ejecutar después de comun.sh.
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Ejecuta como root"; exit 1; }
source /etc/nodo.env
export DEBIAN_FRONTEND=noninteractive

echo "== 1/4 Docker"
apt-get install -y docker.io
systemctl enable --now docker

echo "== 2/4 web-demo (nginx:alpine) en :8088"
install -d /srv/web-demo
echo "<!doctype html><meta charset=utf-8><title>web-demo</title><h1>web-demo</h1><p>Contenedor operativo · Nodo 5 de 5</p>" > /srv/web-demo/index.html
docker rm -f web-demo 2>/dev/null || true
docker run -d --name web-demo --restart unless-stopped \
  -p 8088:80 -v /srv/web-demo:/usr/share/nginx/html:ro \
  --log-opt max-size=10m --log-opt max-file=3 nginx:alpine

echo "== 3/4 cAdvisor en ${VPC_IP}:8080 (solo VPC; Docker se salta ufw, por eso se ata a la IP privada)"
docker rm -f cadvisor 2>/dev/null || true
docker run -d --name cadvisor --restart unless-stopped \
  -p "${VPC_IP}:8080:8080" \
  -v /:/rootfs:ro -v /var/run:/var/run:ro -v /sys:/sys:ro -v /var/lib/docker/:/var/lib/docker:ro \
  ghcr.io/google/cadvisor:v0.49.1

echo "== 4/4 Firewall y sudoers"
ufw allow 8088/tcp comment 'web-demo publico'
ufw allow in on "$VPC_IFACE" from "$ADMIN_IP" to any port 8080 proto tcp comment 'cAdvisor'
cat > /etc/sudoers.d/opsbot <<'EOT'
opsbot ALL=(root) NOPASSWD: /usr/bin/docker ps *, /usr/bin/docker inspect web-demo, /usr/bin/docker logs --tail 200 web-demo, /usr/bin/docker start web-demo, /usr/bin/docker restart web-demo
EOT
chmod 440 /etc/sudoers.d/opsbot; visudo -cf /etc/sudoers.d/opsbot
echo "Listo. curl -s localhost:8088 ; curl -s ${VPC_IP}:8080/metrics | head -n 3"
