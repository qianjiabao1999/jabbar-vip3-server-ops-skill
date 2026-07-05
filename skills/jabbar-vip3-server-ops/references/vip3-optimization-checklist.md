# VIP3 Optimization Checklist

Use this checklist when operating the live Jabbar VIP3 server manually.

## Baseline And Backup

1. Confirm the SSH target resolves to the intended VPS.
2. Record hostname, uptime, memory, disk, active services, listening ports, and reboot state.
3. Back up these files before edits:
   - `/etc/ssh/sshd_config`
   - `/etc/ssh/sshd_config.d`
   - `/usr/local/etc/xray/config.json`
   - `/etc/nginx/nginx.conf`
   - `/etc/nginx/sites-available`
   - `/etc/nginx/sites-enabled`
   - `/etc/nftables.conf`
   - `/etc/nftables-xray-guard.nft`
   - `/etc/letsencrypt/renewal-hooks`
4. Save `nft list ruleset`, `iptables-save`, `ss -tulpen`, and service status in the backup directory.

## Reboot

If `/run/reboot-required` exists, ask the user before rebooting. After reboot, wait for SSH and verify:

```bash
systemctl is-active xray nginx
curl -kfsS --max-time 8 -o /dev/null -w '%{http_code}\n' https://vip3.jabbarsourcing.com/
```

## Firewall

Keep the Xray guard focused on TCP 443. Remove stale `8443` and `8444` from `/etc/nftables-xray-guard.nft`, validate with `nft -c -f /etc/nftables.conf`, then reload nftables.

## SSH Hardening

Use a drop-in file instead of rewriting the main sshd config:

```text
PermitRootLogin prohibit-password
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
X11Forwarding no
MaxAuthTries 3
LoginGraceTime 30
ClientAliveInterval 60
ClientAliveCountMax 3
```

Run `sshd -t`, reload SSH, then verify a new SSH session.

## Security Updates

Install `unattended-upgrades`, enable security updates, and keep automatic reboot disabled.

## Certbot And Nginx

Install a deploy hook:

```bash
nginx -t >/dev/null
systemctl reload nginx
```

Verify `certbot certificates` and keep port 80 open for renewal.

## Xray Service User

Prefer a dedicated `xray:xray` system user over `nobody`. Use a systemd drop-in:

```ini
[Service]
User=xray
Group=xray
```

Set `/usr/local/etc/xray/config.json` to `root:xray 0640`, run `xray run -test`, then restart Xray.

## Final Verification

Expected public ports:

- TCP 22 SSH
- TCP 80 nginx HTTP/certbot
- TCP 443 Xray

Expected local-only ports:

- `127.0.0.1:10085` Xray API
- `127.0.0.1:9443` nginx fallback

Confirm old ports are absent: `8443`, `8444`, `9445`, `8088`.
