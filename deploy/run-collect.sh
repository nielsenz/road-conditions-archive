#!/usr/bin/env bash
set -euo pipefail

# Run one road-conditions collection cycle on Hetzner.
# Optional env vars (configured in /etc/default/road-conditions-archive):
#   REPO_DIR=/opt/road-conditions-archive
#   PYTHON_BIN=/usr/bin/python3
#   PUSH_GITHUB=1            # set to 1 to mirror changed snapshots to GitHub
#   HEALTHCHECK_URL=https://hc-ping.com/<uuid>

REPO_DIR="${REPO_DIR:-/opt/road-conditions-archive}"
PYTHON_BIN="${PYTHON_BIN:-python3}"
PUSH_GITHUB="${PUSH_GITHUB:-0}"
HEALTHCHECK_URL="${HEALTHCHECK_URL:-}"

cd "$REPO_DIR"

set +e
"$PYTHON_BIN" collect.py
COLLECT_RC=$?
set -e

# Even when a single source newly fails (rc=1), health.json was updated.
# Still mirror to GitHub if enabled, then exit with collect.py's status.
if [ "$PUSH_GITHUB" = "1" ]; then
    git add data
    if ! git diff --cached --quiet; then
        git -c user.name="nhl-cloud-roadcond" \
            -c user.email="roadcond@nhl-cloud.local" \
            commit -m "Conditions $(date -u +%Y-%m-%dT%H:%MZ)" >/dev/null
        for attempt in 1 2 3; do
            if git pull --rebase --autostash --quiet && git push --quiet; then
                break
            fi
            # Never leave rebase conflict markers in live data/ served by Caddy.
            git rebase --abort 2>/dev/null || true
            sleep $((attempt * 5))
        done
    fi
fi

if [ -n "$HEALTHCHECK_URL" ]; then
    if [ "$COLLECT_RC" -eq 0 ]; then
        curl -fsS -m 10 --retry 2 "$HEALTHCHECK_URL" >/dev/null || true
    else
        curl -fsS -m 10 --retry 2 "${HEALTHCHECK_URL}/fail" >/dev/null || true
    fi
fi

exit "$COLLECT_RC"
