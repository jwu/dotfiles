#!/bin/sh
# Receive a WgetCloud configuration over SSH and apply it transactionally.
set -eu
umask 077

config=/etc/mihomo/config.yaml
backup_dir=/var/lib/mihomo-subscription
service=mihomo.service

exec 9>/run/lock/mihomo-subscription.lock
flock -x 9
candidate=$(mktemp /etc/mihomo/.subscription.XXXXXXXX)
trap 'rm -f "$candidate"' EXIT
cat >"$candidate"
if [ "$(sha256sum <"$candidate" | awk '{ print $1 }')" != "${1:?Expected configuration checksum}" ]; then
  echo 'Configuration transfer was incomplete. Kept the current configuration.' >&2
  exit 1
fi

subscription_url() {
  awk 'NR == 1 && $1 == "#!MANAGED-CONFIG" && $2 ~ /^https:\/\// { print $2 } NR == 1 { exit }' "$1"
}

url=$(subscription_url "$config")
if [ -z "$url" ] || [ "$url" != "$(subscription_url "$candidate")" ]; then
  echo 'Downloaded configuration does not match the installed subscription.' >&2
  exit 1
fi

/usr/local/bin/mihomo-overlay "$candidate"
if ! grep -qx 'mixed-port: 7890' "$candidate" ||
   ! grep -qx 'proxies:' "$candidate" || ! grep -qx 'rules:' "$candidate" ||
   ! mihomo -t -d /etc/mihomo -f "$candidate" >/dev/null 2>&1; then
  echo 'Downloaded configuration failed validation. Kept the current configuration.' >&2
  exit 1
fi
if cmp -s "$candidate" "$config"; then
  echo 'Configuration is up to date.'
  exit 0
fi

install -d -m 0700 "$backup_dir"
cp -p "$config" "$backup_dir/previous.yaml"
chown --reference="$config" "$candidate"
chmod --reference="$config" "$candidate"
mv -f "$candidate" "$config"

healthy() {
  for attempt in 1 2 3 4 5; do
    if systemctl is-active --quiet "$service"; then
      status=$(curl --silent --noproxy '*' --max-time 2 -o /dev/null -w '%{http_code}' \
        http://127.0.0.1:9090/version) || status=''
      case "$status" in 200|401) return 0 ;; esac
    fi
    sleep 1
  done
  return 1
}

if systemctl restart "$service" && healthy; then
  echo 'Refreshed Mihomo.'
  exit 0
fi

# Reuse the same filesystem for restoring the active configuration.
cp -p "$backup_dir/previous.yaml" "$candidate"
mv -f "$candidate" "$config"
if systemctl restart "$service" && healthy; then
  echo 'Mihomo failed to start with the refresh. Restored the previous configuration.' >&2
else
  echo 'Restored the previous configuration, but Mihomo is unavailable.' >&2
fi
exit 1
