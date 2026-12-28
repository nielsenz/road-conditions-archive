#!/usr/bin/env bash
set -euo pipefail

# Idempotent installer for Hetzner (Ubuntu/Debian with systemd + Python 3.12+).
# Usage:
#   sudo ./deploy/install.sh --domain roads.bigbearmap.com [--push-github] [--healthcheck-url URL]

DOMAIN=""
PUSH_GITHUB="0"
HEALTHCHECK_URL=""
REPO_DIR="/opt/road-conditions-archive"
SERVICE_USER="roadcond"

while [ $# -gt 0 ]; do
    case "$1" in
        --domain) DOMAIN="$2"; shift 2 ;;
        --push-github) PUSH_GITHUB="1"; shift ;;
        --healthcheck-url) HEALTHCHECK_URL="$2"; shift 2 ;;
        --repo-dir) REPO_DIR="$2"; shift 2 ;;
        --user) SERVICE_USER="$2"; shift 2 ;;
        *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
done

if [ "$(id -u)" -ne 0 ]; then
    echo "Run as root (sudo ./deploy/install.sh ...)" >&2
    exit 1
fi

PYTHON_BIN="$(command -v python3.12 || command -v python3)"
"$PYTHON_BIN" -c 'import sys; assert sys.version_info >= (3, 12), sys.version'

if ! id "$SERVICE_USER" >/dev/null 2>&1; then
    useradd --system --create-home --shell /bin/bash "$SERVICE_USER"
fi

if [ ! -d "$REPO_DIR" ]; then
    echo "Expected repo checked out at $REPO_DIR" >&2
    exit 1
fi

chmod +x "$REPO_DIR/deploy/run-collect.sh"
chown -R "$SERVICE_USER:$SERVICE_USER" "$REPO_DIR"

cat > /etc/default/road-conditions-archive <<EOF
REPO_DIR=$REPO_DIR
PYTHON_BIN=$PYTHON_BIN
PUSH_GITHUB=$PUSH_GITHUB
HEALTHCHECK_URL=$HEALTHCHECK_URL
EOF
chmod 640 /etc/default/road-conditions-archive
chown root:"$SERVICE_USER" /etc/default/road-conditions-archive

sed -e "s|/opt/road-conditions-archive|$REPO_DIR|g" \
    -e "s|User=roadcond|User=$SERVICE_USER|g" \
    -e "s|Group=roadcond|Group=$SERVICE_USER|g" \
    "$REPO_DIR/deploy/road-conditions-collect.service" \
    > /etc/systemd/system/road-conditions-collect.service

cp "$REPO_DIR/deploy/road-conditions-collect.timer" \
   /etc/systemd/system/road-conditions-collect.timer

systemctl daemon-reload
systemctl enable --now road-conditions-collect.timer

echo "Running initial verification collection..."
systemctl start road-conditions-collect.service
systemctl status road-conditions-collect.timer --no-pager

if [ -n "$DOMAIN" ]; then
    if [ -d /etc/caddy/conf.d ]; then
        sed -e "s|roads.bigbearmap.com|$DOMAIN|g" \
            -e "s|/opt/road-conditions-archive|$REPO_DIR|g" \
            "$REPO_DIR/deploy/Caddyfile.snippet" \
            > /etc/caddy/conf.d/road-conditions.caddy
        systemctl reload caddy
        echo "Installed Caddy vhost at /etc/caddy/conf.d/road-conditions.caddy for $DOMAIN"
    else
        echo "Note: /etc/caddy/conf.d not found. Add deploy/Caddyfile.snippet (domain=$DOMAIN) to your web server."
    fi
fi

echo "Done. Verify with: curl -s https://${DOMAIN:-<domain>}/current/chain_control.json | head"
