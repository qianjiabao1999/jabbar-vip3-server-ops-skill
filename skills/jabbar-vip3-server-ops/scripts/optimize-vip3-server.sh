#!/usr/bin/env bash
set -Eeuo pipefail

TARGET="jabbarvip3"
DOMAIN="vip3.jabbarsourcing.com"
XRAY_URI_FILE="/root/jabbarvip3-best-xhttp-443.uri"
REBOOT_IF_REQUIRED=0
VERIFY_ONLY=0
PROXY_SMOKE=1

usage() {
  cat <<'EOF'
Usage:
  optimize-vip3-server.sh [options]

Options:
  --target <ssh-target>       SSH target alias or host (default: jabbarvip3)
  --domain <domain>           HTTPS fallback domain (default: vip3.jabbarsourcing.com)
  --xray-uri-file <path>      Remote VLESS URI file for optional smoke test
  --reboot-if-required        Reboot if /run/reboot-required exists, then wait for SSH
  --verify-only               Run read-only verification only
  --skip-proxy-smoke          Skip local temporary Xray client smoke test
  -h, --help                  Show help

Examples:
  optimize-vip3-server.sh --verify-only
  optimize-vip3-server.sh --reboot-if-required
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --target)
      TARGET="${2:?missing target}"
      shift 2
      ;;
    --domain)
      DOMAIN="${2:?missing domain}"
      shift 2
      ;;
    --xray-uri-file)
      XRAY_URI_FILE="${2:?missing URI file path}"
      shift 2
      ;;
    --reboot-if-required)
      REBOOT_IF_REQUIRED=1
      shift
      ;;
    --verify-only)
      VERIFY_ONLY=1
      shift
      ;;
    --skip-proxy-smoke)
      PROXY_SMOKE=0
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

SSH_OPTS=(-o BatchMode=yes -o ServerAliveInterval=15 -o ServerAliveCountMax=3)

quote() {
  printf '%q' "$1"
}

remote_env_prefix() {
  printf 'JABBAR_DOMAIN=%s JABBAR_XRAY_URI_FILE=%s JABBAR_PROXY_SMOKE=%s ' \
    "$(quote "$DOMAIN")" "$(quote "$XRAY_URI_FILE")" "$(quote "$PROXY_SMOKE")"
}

log() {
  printf '[%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*"
}

ssh_remote() {
  ssh "${SSH_OPTS[@]}" "$TARGET" "$@"
}

wait_for_ssh() {
  log "Waiting for SSH on ${TARGET}"
  for _ in $(seq 1 90); do
    if ssh -o BatchMode=yes -o ConnectTimeout=3 "$TARGET" 'printf ready' >/dev/null 2>&1; then
      echo
      log "SSH is ready"
      return 0
    fi
    printf '.'
    sleep 5
  done
  echo
  echo "Timed out waiting for SSH" >&2
  return 1
}

run_remote_backup() {
  log "Creating baseline backup"
  ssh_remote 'bash -s' <<'REMOTE'
set -Eeuo pipefail
TS=$(date -u +%Y%m%d-%H%M%S)
BD="/root/jabbar-vip3-optimize-${TS}"
mkdir -p "$BD"/{ssh,xray,nginx,certbot,apt,systemd}
cp -a /etc/ssh/sshd_config "$BD/ssh/" 2>/dev/null || true
cp -a /etc/ssh/sshd_config.d "$BD/ssh/" 2>/dev/null || true
cp -a /usr/local/etc/xray/config.json "$BD/xray/" 2>/dev/null || true
cp -a /etc/nginx/nginx.conf "$BD/nginx/" 2>/dev/null || true
cp -a /etc/nginx/sites-available "$BD/nginx/" 2>/dev/null || true
cp -a /etc/nginx/sites-enabled "$BD/nginx/" 2>/dev/null || true
cp -a /etc/letsencrypt/renewal-hooks "$BD/certbot/" 2>/dev/null || true
cp -a /etc/apt/apt.conf.d/20auto-upgrades "$BD/apt/" 2>/dev/null || true
cp -a /etc/apt/apt.conf.d/52unattended-upgrades-jabbar "$BD/apt/" 2>/dev/null || true
cp -a /etc/nftables.conf "$BD/" 2>/dev/null || true
cp -a /etc/nftables-xray-guard.nft "$BD/" 2>/dev/null || true
cp -a /etc/systemd/system/xray.service.d "$BD/systemd/" 2>/dev/null || true
nft list ruleset > "$BD/nft-ruleset.txt" 2>&1 || true
iptables-save > "$BD/iptables-save.txt" 2>&1 || true
systemctl status xray nginx nftables --no-pager > "$BD/service-status.txt" 2>&1 || true
ss -tulpen > "$BD/listen-ports.txt" 2>&1 || true
{
  echo "backup_dir=$BD"
  hostnamectl
  uptime
  free -h
  df -h /
  test ! -e /run/reboot-required || echo "reboot_required=yes"
} > "$BD/baseline.txt" 2>&1
cat "$BD/baseline.txt"
REMOTE
}

maybe_reboot() {
  if [ "$REBOOT_IF_REQUIRED" -ne 1 ]; then
    return 0
  fi
  if ssh_remote 'test -e /run/reboot-required'; then
    log "Remote reboot required; rebooting ${TARGET}"
    ssh -o ServerAliveInterval=5 -o ServerAliveCountMax=1 "$TARGET" 'systemctl reboot' || true
    wait_for_ssh
  else
    log "Remote reboot is not required"
  fi
}

run_remote_apply() {
  log "Applying idempotent VIP3 optimizations"
  ssh_remote "$(remote_env_prefix) bash -s" <<'REMOTE'
set -Eeuo pipefail
DOMAIN="${JABBAR_DOMAIN:?missing JABBAR_DOMAIN}"
XRAY_URI_FILE="${JABBAR_XRAY_URI_FILE:-/root/jabbarvip3-best-xhttp-443.uri}"

log() {
  printf '[remote:%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*"
}

backup_one() {
  local path="$1"
  local stamp
  stamp=$(date -u +%Y%m%d-%H%M%S)
  [ ! -e "$path" ] || cp -a "$path" "/root/$(basename "$path").bak-jabbar-${stamp}"
}

log "Installing required maintenance packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y unattended-upgrades logrotate >/tmp/jabbar-vip3-maintenance-packages.log

log "Cleaning nftables Xray guard ports"
if [ -f /etc/nftables-xray-guard.nft ]; then
  backup_one /etc/nftables-xray-guard.nft
  perl -0pi -e 's/tcp dport \{ 443, 8443, 8444 \}/tcp dport 443/g' /etc/nftables-xray-guard.nft
  if [ -f /etc/nftables.conf ]; then
    nft -c -f /etc/nftables.conf
    systemctl reload nftables 2>/dev/null || nft -f /etc/nftables.conf
  fi
fi

log "Hardening SSH"
mkdir -p /etc/ssh/sshd_config.d
backup_one /etc/ssh/sshd_config.d/99-jabbar-hardening.conf
cat > /etc/ssh/sshd_config.d/99-jabbar-hardening.conf <<'EOF'
# Jabbar VPS SSH hardening. Keep root key login, reject password login.
PermitRootLogin prohibit-password
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
X11Forwarding no
MaxAuthTries 3
LoginGraceTime 30
ClientAliveInterval 60
ClientAliveCountMax 3
EOF
sshd -t
systemctl reload ssh 2>/dev/null || systemctl reload sshd

log "Enabling security unattended upgrades without automatic reboot"
mkdir -p /root/jabbar-apt-conf-backups
find /etc/apt/apt.conf.d -maxdepth 1 -type f -name '*.bak-jabbar-*' -exec mv -t /root/jabbar-apt-conf-backups {} + 2>/dev/null || true
backup_one /etc/apt/apt.conf.d/20auto-upgrades
backup_one /etc/apt/apt.conf.d/52unattended-upgrades-jabbar
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
cat > /etc/apt/apt.conf.d/52unattended-upgrades-jabbar <<'EOF'
Unattended-Upgrade::Origins-Pattern {
        "origin=Ubuntu,codename=${distro_codename}-security";
        "origin=UbuntuESMApps,codename=${distro_codename}-apps-security";
        "origin=UbuntuESM,codename=${distro_codename}-infra-security";
};
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::Remove-New-Unused-Dependencies "true";
EOF
systemctl enable --now unattended-upgrades >/dev/null 2>&1 || true
apt-config dump APT::Periodic Unattended-Upgrade::Automatic-Reboot >/tmp/jabbar-vip3-apt-config-check.txt

log "Installing certbot nginx reload hook"
if [ -d /etc/letsencrypt ]; then
  mkdir -p /etc/letsencrypt/renewal-hooks/deploy
  backup_one /etc/letsencrypt/renewal-hooks/deploy/99-reload-nginx.sh
  cat > /etc/letsencrypt/renewal-hooks/deploy/99-reload-nginx.sh <<'EOF'
#!/bin/sh
set -eu
/usr/sbin/nginx -t >/dev/null
/bin/systemctl reload nginx
EOF
  chmod 0755 /etc/letsencrypt/renewal-hooks/deploy/99-reload-nginx.sh
  /etc/letsencrypt/renewal-hooks/deploy/99-reload-nginx.sh
fi

log "Moving Xray to dedicated xray:xray service user"
if systemctl list-unit-files xray.service >/dev/null 2>&1 && [ -f /usr/local/etc/xray/config.json ]; then
  getent group xray >/dev/null || groupadd --system xray
  id xray >/dev/null 2>&1 || useradd --system --gid xray --home-dir /var/lib/xray --no-create-home --shell /usr/sbin/nologin xray
  mkdir -p /var/lib/xray /var/log/xray /etc/systemd/system/xray.service.d
  chown xray:xray /var/lib/xray
  chown root:xray /usr/local/etc/xray/config.json
  chmod 640 /usr/local/etc/xray/config.json
  chown -R xray:xray /var/log/xray
  backup_one /etc/systemd/system/xray.service.d/10-jabbar-user.conf
  cat > /etc/systemd/system/xray.service.d/10-jabbar-user.conf <<'EOF'
[Service]
User=xray
Group=xray
EOF
  /usr/local/bin/xray run -test -config /usr/local/etc/xray/config.json >/tmp/jabbar-vip3-xray-server-test.log 2>&1
  systemctl daemon-reload
  systemctl restart xray
fi

log "Installing logrotate and health check"
cat > /etc/logrotate.d/jabbar-vip3 <<'EOF'
/var/log/xray/access.log /var/log/xray/error.log {
    daily
    rotate 7
    missingok
    notifempty
    compress
    delaycompress
    copytruncate
    create 0600 xray xray
}

/var/log/xray/auto-update.log /var/log/jabbar-vip3-healthcheck.log {
    weekly
    rotate 8
    missingok
    notifempty
    compress
    delaycompress
    copytruncate
    create 0640 root adm
}
EOF

cat > /usr/local/sbin/jabbar-vip3-healthcheck.sh <<EOF
#!/usr/bin/env bash
set -u
LOG=/var/log/jabbar-vip3-healthcheck.log
DOMAIN="${DOMAIN}"
CERT="/etc/letsencrypt/live/${DOMAIN}/fullchain.pem"
log() {
  local msg="\$*"
  printf '%s %s\n' "\$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "\$msg" >> "\$LOG"
  logger -t jabbar-vip3-healthcheck "\$msg"
}
status=0
if ! systemctl is-active --quiet xray; then
  log "xray inactive, restarting"
  systemctl restart xray || status=1
fi
if ! systemctl is-active --quiet nginx; then
  log "nginx inactive, restarting"
  systemctl restart nginx || status=1
fi
if ! ss -H -ltn 'sport = :443' | grep -q ':443'; then
  log "tcp 443 not listening, restarting xray"
  systemctl restart xray || status=1
  sleep 2
fi
if ! curl -kfsS --max-time 8 -o /dev/null "https://\${DOMAIN}/"; then
  log "https fallback check failed for \${DOMAIN}"
  status=1
fi
if [ -r "\$CERT" ] && ! openssl x509 -checkend 1209600 -noout -in "\$CERT" >/dev/null 2>&1; then
  log "certificate expires within 14 days: \${DOMAIN}"
fi
exit "\$status"
EOF
chmod 0755 /usr/local/sbin/jabbar-vip3-healthcheck.sh

cat > /etc/systemd/system/jabbar-vip3-healthcheck.service <<'EOF'
[Unit]
Description=Jabbar VIP3 lightweight health check
Wants=network-online.target
After=network-online.target xray.service nginx.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/jabbar-vip3-healthcheck.sh
EOF

cat > /etc/systemd/system/jabbar-vip3-healthcheck.timer <<'EOF'
[Unit]
Description=Run Jabbar VIP3 health check every 10 minutes

[Timer]
OnBootSec=3min
OnUnitActiveSec=10min
AccuracySec=1min
Persistent=true

[Install]
WantedBy=timers.target
EOF

logrotate -d /etc/logrotate.d/jabbar-vip3 >/tmp/jabbar-vip3-logrotate-debug.log 2>&1
systemd-analyze verify /etc/systemd/system/jabbar-vip3-healthcheck.service /etc/systemd/system/jabbar-vip3-healthcheck.timer /etc/systemd/system/xray.service >/tmp/jabbar-vip3-systemd-verify.log 2>&1 || {
  cat /tmp/jabbar-vip3-systemd-verify.log >&2
  exit 1
}
systemctl daemon-reload
systemctl enable --now jabbar-vip3-healthcheck.timer >/dev/null
systemctl start jabbar-vip3-healthcheck.service
log "Apply phase complete"
REMOTE
}

run_remote_verify() {
  log "Running final verification"
  ssh_remote "$(remote_env_prefix) bash -s" <<'REMOTE'
set -Eeuo pipefail
DOMAIN="${JABBAR_DOMAIN:?missing JABBAR_DOMAIN}"
XRAY_URI_FILE="${JABBAR_XRAY_URI_FILE:-/root/jabbarvip3-best-xhttp-443.uri}"
PROXY_SMOKE="${JABBAR_PROXY_SMOKE:-1}"

echo "services"
systemctl is-active xray nginx nftables unattended-upgrades jabbar-vip3-healthcheck.timer 2>/dev/null || true
systemctl is-active jabbar-xray-auto-update.timer 2>/dev/null || true

echo "xray_user"
systemctl show -p User -p Group --value xray 2>/dev/null | paste -sd ' ' - || true

echo "ports"
ss -tulpen | awk 'NR==1 || /:443|:80|:22|10085|9443|8443|8444|9445|8088/'

echo "old_ports"
if ss -tulpen | grep -E ':(8443|8444|9445|8088)\b'; then
  echo old_ports_found
  exit 1
else
  echo old_ports_absent
fi

echo "nft_guard"
nft list table inet xray_guard 2>/dev/null | grep -E 'tcp dport|blocklist' || true

echo "web"
curl -kfsS --max-time 8 -o /dev/null -w "vip3_https=%{http_code} time=%{time_total}\n" "https://${DOMAIN}/"

echo "resources"
uptime
free -h
df -h /

echo "reboot"
test ! -e /run/reboot-required && echo no_reboot_required || echo reboot_required

echo "versions"
/usr/local/bin/xray version 2>/dev/null | head -n 1 || true
nginx -v 2>&1 || true

if [ "$PROXY_SMOKE" = "1" ] && [ -s "$XRAY_URI_FILE" ] && command -v python3 >/dev/null && [ -x /usr/local/bin/xray ]; then
  echo "proxy_smoke"
  TMPDIR=$(mktemp -d)
  cleanup() {
    if [ -n "${XPID:-}" ]; then kill "$XPID" >/dev/null 2>&1 || true; fi
    rm -rf "$TMPDIR"
  }
  trap cleanup EXIT
  python3 - "$XRAY_URI_FILE" > "$TMPDIR/client.json" <<'PY'
import json
import sys
import urllib.parse

uri = open(sys.argv[1]).read().strip()
u = urllib.parse.urlparse(uri)
q = urllib.parse.parse_qs(u.query)
get = lambda k, d='': q.get(k, [d])[0]
xhttp = {"path": urllib.parse.unquote(get("path", "/")), "mode": get("mode", "packet-up")}
if get("host"):
    xhttp["host"] = get("host")
config = {
    "log": {"loglevel": "warning"},
    "inbounds": [{
        "tag": "socks-in",
        "listen": "127.0.0.1",
        "port": 10808,
        "protocol": "socks",
        "settings": {"udp": True},
    }],
    "outbounds": [{
        "tag": "proxy",
        "protocol": "vless",
        "settings": {"vnext": [{
            "address": u.hostname,
            "port": u.port or 443,
            "users": [{"id": u.username, "encryption": "none"}],
        }]},
        "streamSettings": {
            "network": "xhttp",
            "security": "reality",
            "realitySettings": {
                "serverName": get("sni") or get("serverName") or u.hostname,
                "fingerprint": get("fp", "chrome"),
                "publicKey": get("pbk"),
                "shortId": get("sid", ""),
                "spiderX": urllib.parse.unquote(get("spx", "/")),
            },
            "xhttpSettings": xhttp,
        },
    }, {"tag": "direct", "protocol": "freedom"}],
}
print(json.dumps(config, separators=(",", ":")))
PY
  /usr/local/bin/xray run -test -config "$TMPDIR/client.json" >/tmp/jabbar-vip3-xray-client-test.log 2>&1
  /usr/local/bin/xray run -config "$TMPDIR/client.json" >/tmp/jabbar-vip3-xray-client-run.log 2>&1 &
  XPID=$!
  sleep 2
  curl --socks5-hostname 127.0.0.1:10808 -fsS --max-time 12 https://www.cloudflare.com/cdn-cgi/trace \
    | awk -F= '/^(ip|colo|loc|tls)=/{print "proxy_"$1"="$2}'
else
  echo "proxy_smoke_skipped"
fi
REMOTE
}

main() {
  log "Target: ${TARGET}"
  log "Domain: ${DOMAIN}"
  if [ "$VERIFY_ONLY" -eq 1 ]; then
    run_remote_verify
    return
  fi
  run_remote_backup
  maybe_reboot
  run_remote_apply
  log "Verifying new SSH session after SSH hardening"
  ssh -o BatchMode=yes -o ConnectTimeout=5 "$TARGET" 'echo ssh_verified; whoami; uptime'
  run_remote_verify
}

main "$@"
