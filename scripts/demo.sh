#!/usr/bin/env bash
# demo.sh — reproducible ~10-minute ENIT lab run-through (lab IPs only).
#
#   ./scripts/demo.sh
#
# Never targets a real LAN/internet address. The Windows password is read from
# the git-ignored .env and is never printed. Output is teed to a timestamped
# log under docs/evidence/ for the report.
set -uo pipefail
cd "$(dirname "$0")/.."

[ -f .env ] || { echo "!! .env missing" >&2; exit 1; }
set -a; . ./.env; set +a
: "${WIN_ADMIN_USER:?set in .env}" "${WIN_ADMIN_PASSWORD:?set in .env}"
: "${ELASTIC_PASSWORD:?set in .env}" "${GRAFANA_ADMIN_USER:?set in .env}"
: "${GRAFANA_ADMIN_PASSWORD:?set in .env}"

victim="${WIN_VICTIM_IP:-192.168.56.21}"
r1="${R1_IP:-192.168.29.20}"
# Hard safety gate: refuse anything outside the documented lab addresses.
case "$victim" in 192.168.56.21) ;; *) echo "!! refusal: victim $victim is not a lab IP" >&2; exit 1;; esac
case "$r1" in 192.168.29.20|192.168.56.2) ;; *) echo "!! refusal: R1 $r1 is not a lab IP" >&2; exit 1;; esac

kb="http://127.0.0.1:${KIBANA_PORT:-5602}"
es="http://127.0.0.1:${ELASTICSEARCH_PORT:-9201}"
log="docs/evidence/demo-$(date -u +%Y%m%dT%H%M%SZ).log"
exec > >(tee "$log") 2>&1

step() { printf '\n=== T+%s | %s ===\n' "$1" "$2"; }
count() { # index pattern, query
  curl -sf -u "elastic:$ELASTIC_PASSWORD" -H 'Content-Type: application/json' \
    "$es/$1/_count" -d "{\"query\":$2}" | grep -o '"count":[0-9]*' || echo '"count":n/a'
}

echo "ENIT HIDS/NIDS lab demo — $(date -u +%FT%TZ)"
echo "Targets: R1 $r1 | victim $victim | Kali ${KALI_IP:-192.168.29.129}"
echo "Log: $log"

step 0 "Health baseline"
./scripts/check-lab.sh 2>&1 | grep -E 'OK|WARN|warn' | tail -20 || true

step 1 "Pre-attack counts"
printf 'suricata custom SIDs: '; count 'suricata-*' '{"terms":{"alert.signature_id":[900001,900002,900003]}}'
printf 'wazuh lab rules:      '; count 'wazuh-elk-*' '{"terms":{"rule.id":["100100","100101","100102"]}}'

step 2 "NIDS recon — ICMP to R1, SYN/XMAS to victim"
ping -q -c 12 -i 0.1 "$r1" >/dev/null 2>&1 || true
sudo -n nmap -sS -F -n "$victim" >/dev/null 2>&1 || true
sudo -n nmap -sX -F -n "$victim" >/dev/null 2>&1 || true
sleep 20

step 3 "HIDS brute force — 5 failed logons as nonexistent labghost"
for i in 1 2 3 4 5; do
  timeout 30 nxc winrm "$victim" -u labghost -p 'WrongPass123!' -X whoami >/dev/null 2>&1 || true
done
echo "5 failed logons sent (labghost does not exist; labadmin cannot be locked out)"
sleep 30

step 4 "HIDS FIM + discovery on the victim and Kali"
timeout 90 nxc winrm "$victim" -u "$WIN_ADMIN_USER" -p "$WIN_ADMIN_PASSWORD" \
  -X 'Set-Content -Path C:\Users\Public\labtest\demo.txt -Value ("demo " + (Get-Date -Format o)); & whoami.exe; & systeminfo.exe | Select-Object -First 1' \
  >/dev/null 2>&1 || true
printf 'demo %s\n' "$(date -u +%FT%TZ)" > "${HOME}/labtest/demo.txt" || true
echo "Windows + Linux FIM files and discovery commands executed"
sleep 30

step 5 "Provision Kibana alerting (idempotent)"
./scripts/alerting-init.sh

step 6 "Wait for analysisd, Filebeat and Kibana rule evaluation"
sleep 90

step 7 "End-to-end verification"
printf 'suricata custom SIDs: '; count 'suricata-*' '{"terms":{"alert.signature_id":[900001,900002,900003]}}'
printf 'wazuh 100102:         '; count 'wazuh-elk-*' '{"term":{"rule.id":"100102"}}'
printf 'wazuh 100101:         '; count 'wazuh-elk-*' '{"term":{"rule.id":"100101"}}'
printf 'kibana alert docs:    '; count '.internal.alerts-*' '{"exists":{"field":"kibana.alert.rule.uuid"}}'
echo "Kibana server-log actions:"
sudo -n docker compose -f docker-compose.elk.yml logs kibana 2>&1 | grep 'LAB ALERT' | tail -4 || true
printf 'Grafana health: '; curl -s -o /dev/null -w 'HTTP %{http_code}\n' http://127.0.0.1:3000/api/health

step 8 "Scope reminder"
echo "Containment is policy-based only: FLARE-VM Adapter 1 remains VirtualBox NAT,"
echo "so the victim is NOT internet-contained. No topology/IP/route/firewall change."
echo "Router-to-router OSPF/QoS evidence requires GNS3 link captures, not Suricata."
echo "Demo complete: $(date -u +%FT%TZ)"
