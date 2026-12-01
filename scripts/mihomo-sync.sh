#!/bin/sh
# Download once and send the same subscription to matching Mihomo hosts.
set -eu
umask 077

if [ "$#" -eq 0 ]; then
  echo 'Usage: sh scripts/mihomo-sync.sh SSH_HOST [SSH_HOST ...]' >&2
  exit 2
fi

url=''
for host do
  header=$(ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=yes -- "$host" \
    'sudo -n head -n 1 /etc/mihomo/config.yaml')
  host_url=$(printf '%s\n' "$header" | awk '$1 == "#!MANAGED-CONFIG" { print $2 }')
  authority=${host_url#https://}
  authority=${authority%%/*}
  case "$authority" in
    ''|*[!a-zA-Z0-9.-]*)
      echo "$host does not have a recognized WgetCloud subscription." >&2
      exit 1 ;;
  esac
  case "$host_url" in
    *'"'*|*'\'*) echo "$host has an invalid subscription URL." >&2; exit 1 ;;
  esac
  case "$authority" in
    *.wgetcloud.org|*.wgetcloud.ltd|*.wgetcloud.online|*.wget.co) ;;
    *) echo "$host does not have a recognized WgetCloud subscription." >&2; exit 1 ;;
  esac
  if [ -n "$url" ] && [ "$host_url" != "$url" ]; then
    echo "$host uses a different WgetCloud subscription. Refresh it separately." >&2
    exit 1
  fi
  url=$host_url
done

candidate=$(mktemp)
trap 'rm -f "$candidate"' EXIT
if ! printf 'url = "%s"\n' "$url" | curl --config - --fail --silent --location \
  --proto '=https' --proto-redir '=https' --max-time 45 --max-filesize 10485760 \
  --user-agent 'Clash' --output "$candidate"; then
  echo 'WgetCloud download failed. Check that the five-minute subscription window is open.' >&2
  exit 1
fi

checksum=$(shasum -a 256 <"$candidate" | awk '{ print $1 }')
status=0
for host do
  printf '%s: ' "$host"
  if ! ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=yes -- "$host" \
    sudo -n /usr/local/bin/mihomo-subscription-apply "$checksum" <"$candidate"; then
    status=1
  fi
done
exit "$status"
