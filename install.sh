#!/bin/bash
# Instalator backup-s3.

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Uruchom jako root (sudo)." >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "[1/5] apt: rclone + age..."
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq rclone age ca-certificates

echo "[2/5] /usr/local/bin/backup-s3..."
install -m 0755 "${SCRIPT_DIR}/backup-s3.sh" /usr/local/bin/backup-s3

echo "[3/5] /etc/backup-s3{.conf,/rclone.conf}..."
install -d -m 0750 /etc/backup-s3
CREATED_CONF=0
CREATED_RCLONE=0
if [[ ! -f /etc/backup-s3.conf ]]; then
    install -m 0600 "${SCRIPT_DIR}/backup-s3.conf.example" /etc/backup-s3.conf
    CREATED_CONF=1
fi
if [[ ! -f /etc/backup-s3/rclone.conf ]]; then
    install -m 0600 "${SCRIPT_DIR}/rclone.conf.example" /etc/backup-s3/rclone.conf
    CREATED_RCLONE=1
fi

echo "[4/5] systemd unit + timer (codziennie 03:30 +/- 15min jitter)..."
cat > /etc/systemd/system/backup-s3.service <<'EOF'
[Unit]
Description=backup-s3 (encrypted backup to S3-compatible)
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
Nice=10
IOSchedulingClass=best-effort
IOSchedulingPriority=7
ExecStart=/usr/local/bin/backup-s3
EOF

cat > /etc/systemd/system/backup-s3.timer <<'EOF'
[Unit]
Description=Daily backup-s3

[Timer]
OnCalendar=*-*-* 03:30:00
RandomizedDelaySec=15m
Persistent=true

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload

echo "[5/5] Done."
echo
echo "============ DALSZE KROKI ============"
[[ $CREATED_CONF -eq 1 ]]   && echo "  1. Edytuj /etc/backup-s3.conf  (RECIPIENTS, BACKUP_DIRS, BUCKET_NAME)"
[[ $CREATED_RCLONE -eq 1 ]] && echo "  2. Edytuj /etc/backup-s3/rclone.conf  (access_key_id + secret_access_key)"
echo "  3. Test:   sudo backup-s3"
echo "  4. Timer:  sudo systemctl enable --now backup-s3.timer"
echo "  5. Status: systemctl status backup-s3.timer  |  journalctl -u backup-s3"
echo "======================================"
