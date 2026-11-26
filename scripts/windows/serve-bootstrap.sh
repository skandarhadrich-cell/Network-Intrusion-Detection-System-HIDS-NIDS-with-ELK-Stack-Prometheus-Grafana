#!/usr/bin/env bash
# serve-bootstrap.sh — render bootstrap.ps1 with the .env password and serve it
# once, on the lab address, for at most one hour.
#
#   ./scripts/windows/serve-bootstrap.sh          # foreground
#   ./scripts/windows/serve-bootstrap.sh --bg     # background, log to /tmp
#
# Then, in the FLARE-VM, open an elevated PowerShell and run:
#   iwr http://192.168.29.129:8000/bootstrap.ps1 -UseBasicParsing | iex
set -euo pipefail

cd "$(dirname "$0")/../.."
[ -f .env ] || { echo "!! .env missing" >&2; exit 1; }
set -a
# shellcheck disable=SC1091
. ./.env
set +a
: "${WIN_ADMIN_PASSWORD:?WIN_ADMIN_PASSWORD missing from .env}"

OUT="${TMPDIR:-/tmp}/opencode/wazuh-bootstrap"
mkdir -p "$OUT"
chmod 700 "$OUT"
umask 077
sed "s|__WIN_ADMIN_PASSWORD__|${WIN_ADMIN_PASSWORD}|" \
  scripts/windows/bootstrap.ps1.tpl > "$OUT/bootstrap.ps1"
chmod 600 "$OUT/bootstrap.ps1"

echo "rendered: $OUT/bootstrap.ps1"
echo "URL     : http://192.168.29.129:8000/bootstrap.ps1"
echo "command : iwr http://192.168.29.129:8000/bootstrap.ps1 -UseBasicParsing | iex"

if [ "${1:-}" = "--bg" ]; then
  nohup timeout 3600 python3 -m http.server 8000 --bind 192.168.29.129 \
    --directory "$OUT" > "$OUT/http.log" 2>&1 &
  echo $! > "$OUT/http.pid"
  echo "serving in background (pid $(cat "$OUT/http.pid"), 1 h max)"
else
  exec timeout 3600 python3 -m http.server 8000 --bind 192.168.29.129 --directory "$OUT"
fi
