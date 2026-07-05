# Jabbar VIP3 Server Ops Skill

Codex skill for operating the Jabbar VIP3 Xray server:

- `VLESS + REALITY + XHTTP(packet-up)` on TCP 443
- `vip3.jabbarsourcing.com` HTTPS fallback
- nginx, nftables, SSH hardening, certbot, logrotate, and health checks

This repository is intentionally focused on the user's own authorized VPS. It does not contain private keys, UUIDs, REALITY secrets, or node links.

## Layout

```text
skills/jabbar-vip3-server-ops/
├── SKILL.md
├── agents/openai.yaml
├── references/vip3-optimization-checklist.md
└── scripts/optimize-vip3-server.sh
```

## Install Locally

```bash
git clone https://github.com/qianjiabao1999/jabbar-vip3-server-ops-skill.git
mkdir -p ~/.codex/skills
ln -s "$(pwd)/jabbar-vip3-server-ops-skill/skills/jabbar-vip3-server-ops" ~/.codex/skills/jabbar-vip3-server-ops
```

Restart Codex or rescan skills after installing.

## Use The Script Directly

Read-only verification:

```bash
bash skills/jabbar-vip3-server-ops/scripts/optimize-vip3-server.sh \
  --target jabbarvip3 \
  --domain vip3.jabbarsourcing.com \
  --verify-only
```

Apply the optimization pass:

```bash
bash skills/jabbar-vip3-server-ops/scripts/optimize-vip3-server.sh \
  --target jabbarvip3 \
  --domain vip3.jabbarsourcing.com
```

Apply and reboot first if Ubuntu says a reboot is required:

```bash
bash skills/jabbar-vip3-server-ops/scripts/optimize-vip3-server.sh \
  --target jabbarvip3 \
  --domain vip3.jabbarsourcing.com \
  --reboot-if-required
```

## What It Does

- Creates a timestamped backup under `/root/jabbar-vip3-optimize-*`
- Optionally reboots if `/run/reboot-required` exists
- Keeps nftables Xray guard focused on TCP 443
- Hardens SSH while preserving key-based root login
- Enables Ubuntu security-only unattended upgrades without automatic reboot
- Adds certbot deploy hook for `nginx -t && systemctl reload nginx`
- Runs Xray as dedicated `xray:xray` instead of `nobody`
- Adds logrotate rules for Xray and health-check logs
- Adds a systemd health check every 10 minutes
- Verifies ports, services, HTTPS fallback, resources, and optional proxy smoke test

## Safety Notes

- Do not commit real VLESS links, UUIDs, private keys, or server secrets.
- Use `--verify-only` before live changes.
- Use `--reboot-if-required` only when a brief disconnect is acceptable.
- The script expects a working SSH target, usually `jabbarvip3`.

## Release

Tags use semantic versions. The initial release is `v0.1.0`.
