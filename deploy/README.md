# Hetzner Migration Guide

Moves the 10-minute GitHub Actions collector to a reliable 5-minute `systemd` timer on Hetzner, serving JSON over HTTPS with CORS + 60s caching while keeping GitHub as an optional backup mirror.

## 1. Point DNS
Create an `A` (and optional `AAAA`) record for your chosen subdomain (e.g. `roads.bigbearmap.com`) pointing to your Hetzner box IP (DNS-only / grey cloud if using Cloudflare, or proxied with 60s TTL).

## 2. Clone and install on Hetzner
```bash
sudo git clone https://github.com/nielsenz/road-conditions-archive.git /opt/road-conditions-archive
cd /opt/road-conditions-archive
sudo ./deploy/install.sh --domain roads.bigbearmap.com
```
Optional flags:
- `--push-github`: mirror changed snapshots back to GitHub (configure a repo-scoped deploy key in `/home/roadcond/.ssh/id_ed25519` and set remote to SSH `git@github.com:nielsenz/road-conditions-archive.git`).
- `--healthcheck-url https://hc-ping.com/<uuid>`: dead-man's ping so you only hear about it if polling ever stops.

## 3. Verify live JSON
```bash
curl -fsS -I https://roads.bigbearmap.com/current/chain_control.json
# Expect: HTTP/2 200, access-control-allow-origin: *, cache-control: public, max-age=60...
```

## 4. Point the sites to Hetzner (with GitHub fallback)
In both:
- `travel-sites/big-bear-maps/static/js/chain-status.js`
- `travel-sites/lake-arrowhead/static/chain-status.js`

Set `PRIMARY_BASE = "https://roads.bigbearmap.com/current/"` (leaving `FALLBACK_BASE` pointing at `raw.githubusercontent.com`), rebuild, and deploy.

## 5. Turn off the GitHub Actions cron (only after step 3–4 are verified)
Remove the `schedule:` block from `.github/workflows/collect.yml` (keeping `workflow_dispatch:` for manual runs).

## 6. Stall check
`road-feed-stall-check.timer` runs `deploy/stall_check.py` every 5 minutes. It fails when a
published file is unreachable or more than 25 minutes old.
```bash
cd /opt/road-conditions-archive
cp deploy/road-feed-stall-check.{service,timer} /etc/systemd/system/
install -m 640 -g roadcond /dev/null /etc/default/road-feed-stall-check   # first install only
systemctl daemon-reload && systemctl enable --now road-feed-stall-check.timer
journalctl -u road-feed-stall-check -n 5
```
To be alerted, create a healthchecks.io check (period 5 minutes, grace 20) and put
`STALL_PING_URL=https://hc-ping.com/<uuid>` in `/etc/default/road-feed-stall-check`. Keep it
separate from the collector's `HEALTHCHECK_URL`, whose success pings would clear a stall
alert. Without a URL, failures appear only in the journal and `systemctl --failed`.
