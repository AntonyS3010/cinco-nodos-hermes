#!/usr/bin/env bash
# comun.sh — base común para los 5 nodos (Debian 13, VPS Clouding.io)
# Ejecutar como root en cada nodo, DESPUÉS de habilitar la VPC y fijar su IP 10.20.10.x:
#   OPSBOT_PUBKEY="ssh-ed25519 AAAA... opsbot@servermain" bash comun.sh nodo1-apache
# Variables opcionales: ADMIN_IP (por defecto 10.20.10.10 = servermain)
set -euo pipefail

NOMBRE="${1:?Uso: bash comun.sh <nombre-del-nodo>}"
: "${OPSBOT_PUBKEY:?Falta la variable OPSBOT_PUBKEY (clave pública de opsbot en servermain)}"
ADMIN_IP="${ADMIN_IP:-10.20.10.10}"
[ "$(id -u)" -eq 0 ] || { echo "Ejecuta como root (sudo -i)"; exit 1; }

ARCH="$(dpkg --print-architecture)"
NODE_EXP_VER="1.8.2"
export DEBIAN_FRONTEND=noninteractive

# Interfaz de la VPC = la que tiene una IP 10.20.10.x
VPC_IFACE="$(ip -4 -o addr show | awk '$4 ~ /^10\.20\.10\./ {print $2; exit}')"
[ -n "$VPC_IFACE" ] || { echo "No hay IP 10.20.10.x. Habilita la VPC y asigna la IP primero."; exit 1; }
VPC_IP="$(ip -4 -o addr show dev "$VPC_IFACE" | awk '{print $4}' | cut -d/ -f1 | head -n1)"
echo "VPC: interfaz $VPC_IFACE, IP $VPC_IP, administrador $ADMIN_IP"

echo "== 1/7 Actualizando el sistema"
apt-get update
apt-get -y upgrade
apt-get install -y curl ca-certificates ufw sudo tar openssl

echo "== 2/7 Hostname del sistema: $NOMBRE"
hostnamectl set-hostname "$NOMBRE"
if grep -q '^127\.0\.1\.1' /etc/hosts; then
  sed -i "s/^127\.0\.1\.1.*/127.0.1.1\t$NOMBRE/" /etc/hosts
else
  printf '127.0.1.1\t%s\n' "$NOMBRE" >> /etc/hosts
fi

echo "== 3/7 journald limitado a 100M"
mkdir -p /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/limite.conf <<'EOT'
[Journal]
SystemMaxUse=100M
EOT
systemctl restart systemd-journald

echo "== 4/7 node_exporter $NODE_EXP_VER ($ARCH) en :9100"
id node_exporter &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin node_exporter
TMP="$(mktemp -d)"
curl -fsSL -o "$TMP/ne.tar.gz" \
  "https://github.com/prometheus/node_exporter/releases/download/v${NODE_EXP_VER}/node_exporter-${NODE_EXP_VER}.linux-${ARCH}.tar.gz"
tar xzf "$TMP/ne.tar.gz" -C "$TMP"
install -m 0755 "$TMP/node_exporter-${NODE_EXP_VER}.linux-${ARCH}/node_exporter" /usr/local/bin/node_exporter
rm -rf "$TMP"
cat > /etc/systemd/system/node_exporter.service <<EOT
[Unit]
Description=Prometheus node_exporter
After=network-online.target
Wants=network-online.target

[Service]
User=node_exporter
ExecStart=/usr/local/bin/node_exporter --web.listen-address=${VPC_IP}:9100
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOT
systemctl daemon-reload
systemctl enable --now node_exporter

echo "== 5/7 Usuario opsbot (solo clave SSH, sin contraseña)"
id opsbot &>/dev/null || useradd -m -s /bin/bash opsbot
usermod -aG systemd-journal opsbot          # leer journalctl sin sudo
install -d -m 700 -o opsbot -g opsbot /home/opsbot/.ssh
printf '%s\n' "$OPSBOT_PUBKEY" > /home/opsbot/.ssh/authorized_keys
chown opsbot:opsbot /home/opsbot/.ssh/authorized_keys
chmod 600 /home/opsbot/.ssh/authorized_keys

echo "== 6/7 SSH: sin contraseña y sin root"
cat > /etc/ssh/sshd_config.d/10-endurecido.conf <<'EOT'
PasswordAuthentication no
PermitRootLogin no
EOT
sshd -t && systemctl reload ssh || echo "AVISO: revisa sshd_config"
# Ojo: si aún no tienes otra clave para entrar como usuario normal, usa la consola web de Clouding.

echo "== 7/7 Firewall ufw (deny por defecto; solo servermain entra por la VPC)"
ufw default deny incoming
ufw default allow outgoing
ufw allow in on "$VPC_IFACE" from "$ADMIN_IP" to any port 22 proto tcp comment 'SSH desde servermain'
ufw allow in on "$VPC_IFACE" from "$ADMIN_IP" to any port 9100 proto tcp comment 'node_exporter'
ufw --force enable

# Guarda datos para los scripts de cada nodo
cat > /etc/nodo.env <<EOT
VPC_IFACE=$VPC_IFACE
VPC_IP=$VPC_IP
ADMIN_IP=$ADMIN_IP
EOT
echo
echo "Listo. Comprueba:  curl -s ${VPC_IP}:9100/metrics | head -n 3"
