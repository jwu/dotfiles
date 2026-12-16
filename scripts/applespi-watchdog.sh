#!/bin/bash
# Rebind applespi when its receive path wedges. Once the driver starts failing
# the touchpad message-length check it drops every packet until re-probed; a
# resume is not the only trigger (see docs/suspend.md). Root only; installed as
# /usr/local/bin/applespi-watchdog by scripts/applespi-resume-fix.sh.
set -euo pipefail

# Require a burst before touching the driver: a rebind drops the built-in
# keyboard for about a second, so do not act on a single stray packet.
threshold=3
window_sec=3
cooldown_sec=10

count=0
window_start=0
last_reset=0

# -n 0 ignores lines logged before the service started. --no-pager keeps the
# stream line-oriented for the read loop.
journalctl -k -f -n 0 -o cat --no-pager | while IFS= read -r line; do
  case "$line" in
    *applespi*"Received corrupted packet (invalid message length"*"tp-len"*) ;;
    *) continue ;;
  esac

  now=$(date +%s)
  if (( now - window_start > window_sec )); then
    count=0
    window_start=$now
  fi
  count=$((count + 1))

  if (( count < threshold || now - last_reset < cooldown_sec )); then
    continue
  fi

  count=0
  window_start=0
  last_reset=$now
  logger -t applespi-watchdog "corrupted touchpad packets; rebinding applespi"
  if /usr/local/bin/applespi-reset; then
    logger -t applespi-watchdog "applespi rebound"
  fi
done
