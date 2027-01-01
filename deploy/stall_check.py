#!/usr/bin/env python3
"""Check that the public road feed is still being refreshed.

Reads the Last-Modified header of each published file over HTTPS, so it covers
the collector, its timer and the web server together. collect.py rewrites a file
only after a successful fetch, so an old file means that source has stalled.

Healthy: GET $STALL_PING_URL. Stalled: POST the reason to $STALL_PING_URL/fail
and exit 1, which also marks the systemd unit failed. Use a healthchecks.io check
with a 5-minute period: because it expects regular pings, it also alerts when
this whole machine is down. With no URL set, results go to the journal only.
"""
import os
import sys
import time
import urllib.request
from email.utils import parsedate_to_datetime

BASE = os.environ.get('STALL_BASE_URL', 'https://roads.bigbearmap.com/current/')
MAX_AGE = int(os.environ.get('STALL_MAX_AGE_MINUTES', '25'))
PING = os.environ.get('STALL_PING_URL', '').rstrip('/')
FILES = ('chain_control.json', 'highway_text.json',
         'nws/big-bear-lake.json', 'nws/lake-arrowhead.json')
AGENT = {'User-Agent': 'feed-stall-check/1.0'}


def problem(name):
    """Return why this file is unhealthy, or None."""
    for attempt in range(2):
        try:
            request = urllib.request.Request(BASE + name, method='HEAD', headers=AGENT)
            with urllib.request.urlopen(request, timeout=10) as response:
                modified = response.headers.get('Last-Modified')
            break
        except OSError as e:
            if attempt:
                return f'{name}: unreachable ({e})'
            time.sleep(3)
    if not modified:
        return f'{name}: no Last-Modified header'
    age = (time.time() - parsedate_to_datetime(modified).timestamp()) / 60
    return f'{name}: {age:.0f} min old' if age > MAX_AGE else None


def main():
    problems = [p for p in map(problem, FILES) if p]
    message = '; '.join(problems) or f'ok: {len(FILES)} files under {MAX_AGE} min old'
    print(message, file=sys.stderr if problems else sys.stdout)
    if PING:
        # The body leaves out the host; it goes to an outside service.
        request = urllib.request.Request(
            PING + ('/fail' if problems else ''), headers=AGENT,
            data='; '.join(problems).encode() if problems else None)
        try:
            urllib.request.urlopen(request, timeout=10).close()
        except OSError as e:
            print(f'ping failed: {e}', file=sys.stderr)
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
