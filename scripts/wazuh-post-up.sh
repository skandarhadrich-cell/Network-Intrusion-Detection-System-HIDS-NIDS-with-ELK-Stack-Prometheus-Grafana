#!/usr/bin/env bash
# wazuh-post-up.sh — repair the shared agent groups after a container recreate.
#
# Why: docker compose bind-mounts agent-windows.conf into
# /var/ossec/etc/shared/windows/, a directory that does not exist in the image.
# Docker creates it as root, so wazuh-remoted cannot write merged.mg and logs:
#   ERROR: Unable to open file: 'etc/shared/windows/merged.mg' (Permission denied)
#
# The "windows" group also needs the rootcheck databases that ship only in the
# "default" group, otherwise the Windows agent logs:
#   rootcheck: ERROR: No winmalware file: './shared/win_malware_rcl.txt'
#
# Run after every `docker compose up -d` that recreates the manager container.
# Idempotent.
set -euo pipefail

cd "$(dirname "$0")/.."

if docker info >/dev/null 2>&1; then DC="docker compose"; else DC="sudo -n docker compose"; fi

CID=$($DC ps -q wazuh.manager)
[ -n "$CID" ] || { echo "!! wazuh.manager is not running" >&2; exit 1; }

$DC exec -u root -T wazuh.manager sh -c '
  set -e
  for d in /var/ossec/etc/shared/default /var/ossec/etc/shared/windows; do
    [ -d "$d" ] && chown wazuh:wazuh "$d"
  done
  # rootcheck databases: copy the Windows ones into the windows group
  for f in win_malware_rcl.txt win_applications_rcl.txt win_audit_rcl.txt; do
    src="/var/ossec/etc/shared/default/$f"
    dst="/var/ossec/etc/shared/windows/$f"
    if [ -f "$src" ] && [ ! -f "$dst" ]; then cp "$src" "$dst"; fi
  done
  chown wazuh:wazuh /var/ossec/etc/shared/windows/*.txt 2>/dev/null || true
  ls -ld /var/ossec/etc/shared/*/ | sed "s/^/   /"
'
echo "OK: shared group directories owned by wazuh (rootcheck files present)"
