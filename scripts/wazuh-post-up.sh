#!/usr/bin/env bash
# wazuh-post-up.sh — repair the ownership of the shared agent groups.
#
# Why: docker compose bind-mounts agent-windows.conf into
# /var/ossec/etc/shared/windows/, a directory that does not exist in the image.
# Docker creates it as root, so wazuh-remoted cannot write merged.mg and logs:
#   ERROR: Unable to open file: 'etc/shared/windows/merged.mg' (Permission denied)
#
# Run after every `docker compose up -d` that recreates the manager container.
# Idempotent.
set -euo pipefail

cd "$(dirname "$0")/.."

if docker info >/dev/null 2>&1; then DC="docker compose"; else DC="sudo -n docker compose"; fi

CID=$($DC ps -q wazuh.manager)
[ -n "$CID" ] || { echo "!! wazuh.manager is not running" >&2; exit 1; }

$DC exec -u root -T wazuh.manager sh -c '
  for d in /var/ossec/etc/shared/default /var/ossec/etc/shared/windows; do
    [ -d "$d" ] && chown wazuh:wazuh "$d"
  done
  ls -ld /var/ossec/etc/shared/*/ | sed "s/^/   /"
'
echo "OK: shared group directories owned by wazuh"
