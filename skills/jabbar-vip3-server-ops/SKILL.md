---
name: jabbar-vip3-server-ops
description: Operate, harden, and verify the Jabbar VIP3 Xray VLESS+REALITY+XHTTP server. Use when the user asks to optimize, secure, reboot, audit, maintain, or health-check the vip3.jabbarsourcing.com / jabbarvip3 VPS, especially for Xray, nginx, nftables, SSH hardening, unattended-upgrades, certbot hooks, log rotation, and proxy smoke tests.
---

# Jabbar VIP3 Server Ops

## Operating Boundary

This skill is for the user's own `jabbarvip3` VPS and its Xray `VLESS + REALITY + XHTTP(packet-up)` main line on TCP 443. Treat the server as live production.

Default target and domain:

```bash
TARGET=jabbarvip3
DOMAIN=vip3.jabbarsourcing.com
```

Never print full node URIs, UUIDs, private keys, REALITY keys, SSH private key paths, or complete config files in the final answer. Summarize status and redact secrets.

## Quick Workflow

Use the bundled script for repeatable operations:

```bash
skills/jabbar-vip3-server-ops/scripts/optimize-vip3-server.sh --target jabbarvip3 --domain vip3.jabbarsourcing.com --verify-only
```

For a full idempotent optimization pass after the user has asked for changes:

```bash
skills/jabbar-vip3-server-ops/scripts/optimize-vip3-server.sh --target jabbarvip3 --domain vip3.jabbarsourcing.com
```

Only include `--reboot-if-required` after the user explicitly accepts a brief disconnect:

```bash
skills/jabbar-vip3-server-ops/scripts/optimize-vip3-server.sh --target jabbarvip3 --domain vip3.jabbarsourcing.com --reboot-if-required
```

The script:

- creates a timestamped remote backup under `/root/jabbar-vip3-optimize-*`
- optionally reboots if `/run/reboot-required` exists
- cleans stale nftables guard ports, keeping TCP 443
- hardens SSH through a drop-in file
- enables security-only unattended upgrades without automatic reboot
- adds a certbot deploy hook that validates and reloads nginx
- rotates Xray and health-check logs
- moves Xray from `nobody` to a dedicated `xray:xray` service user
- installs a lightweight 10-minute systemd health check
- verifies services, ports, HTTPS fallback, resources, and optional proxy smoke test

## Manual Checklist

If not using the script, follow `references/vip3-optimization-checklist.md`. Keep the order: backup, reboot if needed, verify recovery, firewall cleanup, SSH hardening, security updates, certbot hook, log/health check, final verification.

## Safety Rules

- Do not delete nodes, change Xray ports, uninstall Xray, or stop nginx unless the user explicitly asks.
- Keep public listening ports limited to SSH 22, nginx HTTP 80, and Xray TCP 443 unless the user asks to add another line.
- Keep nginx fallback local-only on `127.0.0.1:9443`.
- Keep Xray API local-only on `127.0.0.1:10085`.
- Keep `www.jabbarsourcing.com` out of scope; do not change its DNS or website deployment.
- Use `xray run -test -config /usr/local/etc/xray/config.json` before restarting Xray.
- After SSH changes, open a new SSH session and verify login still works.
- After every live change, verify `xray`, `nginx`, `nftables`, timers, public ports, and `https://vip3.jabbarsourcing.com/`.

## Reporting

Final reports should include:

- what changed
- backup path
- active public ports
- service states
- whether old ports are absent
- whether proxy smoke test passed
- resource snapshot

Avoid long raw command output unless the user asks for logs.
