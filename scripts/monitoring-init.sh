#!/usr/bin/env bash
# monitoring-init.sh — render the SNMP community into snmp.yml (never commit it).
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f .env ] || { echo "!! .env missing" >&2; exit 1; }
set -a; . ./.env; set +a
: "${SNMP_COMMUNITY:?set SNMP_COMMUNITY in .env}"
if grep -Fqx "SNMP_COMMUNITY=$SNMP_COMMUNITY" .env.example; then
  echo "!! SNMP_COMMUNITY is still the example placeholder" >&2
  exit 1
fi
mkdir -p monitoring/config
umask 077
python3 - <<'PY'
import os
src = open('monitoring/snmp/snmp.yml.tpl').read()
open('monitoring/config/snmp.yml', 'w').write(
    src.replace('__SNMP_COMMUNITY__', os.environ['SNMP_COMMUNITY']))
PY
chmod 600 monitoring/config/snmp.yml
echo "OK: rendered monitoring/config/snmp.yml (mode 600, git-ignored)"
