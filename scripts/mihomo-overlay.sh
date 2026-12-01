#!/bin/sh
# Preserve the local port and rule overrides when the subscription is replaced.
# ExecStartPre also reapplies these settings when the service starts.
set -eu

config=${1:-/etc/mihomo/config.yaml}
rules=${config%/*}/local-rules.list
[ -f "$config" ] || exit 0

if ! grep -qx 'mixed-port: 7890' "$config"; then
  sed -i 's/^mixed-port:.*/mixed-port: 7890/' "$config"
fi

marker='# local-routing-overrides'
if [ -s "$rules" ] && ! grep -Fxq "$marker" "$config"; then
  grep -qx 'rules:' "$config"
  sed -i -e "/^rules:\$/a $marker" -e "/^rules:\$/r $rules" "$config"
fi
