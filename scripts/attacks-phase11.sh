#!/usr/bin/env bash
# attacks-phase11.sh — additional lab-only scenarios from 2026-12-09.
#
#   sudo -v && ./scripts/attacks-phase11.sh
#
# Targets are only R1 192.168.29.20 and the FLARE-VM victim 192.168.56.21.
# Never targets .1, .2, .254, .56.1, .56.100, the real LAN or the internet.
# The Windows password comes from the git-ignored .env and is never printed.
set -uo pipefail
cd "$(dirname "$0")/.."

[ -f .env ] || { echo "!! .env missing" >&2; exit 1; }
set -a; . ./.env; set +a
: "${WIN_ADMIN_USER:?set in .env}" "${WIN_ADMIN_PASSWORD:?set in .env}"
: "${ELASTIC_PASSWORD:?set in .env}"

victim="${WIN_VICTIM_IP:-192.168.56.21}"
r1="${R1_IP:-192.168.29.20}"
case "$victim" in 192.168.56.21) ;; *) echo "!! refusal: victim $victim is not a lab IP" >&2; exit 1;; esac
case "$r1" in 192.168.29.20|192.168.56.2) ;; *) echo "!! refusal: R1 $r1 is not a lab IP" >&2; exit 1;; esac

sudo -n true 2>/dev/null || { echo "!! run: sudo -v (raw scans need sudo -n)" >&2; exit 1; }
command -v nmap >/dev/null || { echo "!! nmap missing" >&2; exit 1; }

es="http://127.0.0.1:${ELASTICSEARCH_PORT:-9201}"
log="docs/evidence/phase11-attacks-$(date -u +%Y%m%dT%H%M%SZ).log"
exec > >(tee "$log") 2>&1

T=$(date -u +%Y-%m-%dT%H:%M:%SZ)
echo "Phase 11 attack run — $T"
echo "Targets: R1 $r1 | victim $victim"
echo "Log: $log"

run_win() { # command, label
  if command -v nxc >/dev/null 2>&1; then
    timeout 90 nxc winrm "$victim" -u "$WIN_ADMIN_USER" -p "$WIN_ADMIN_PASSWORD" \
      -x "$1" >/dev/null 2>&1 && echo "  ok   $2" || echo "  warn $2 failed"
  else
    echo "  skip $2 (nxc missing)"
  fi
}

echo "[NIDS] ICMP sweep";           ping -c 12 -i 0.2 "$victim" >/dev/null 2>&1
echo "[NIDS] XMAS scan";            sudo -n nmap -sX -F -n --max-retries 1 "$victim" >/dev/null 2>&1
echo "[NIDS] NULL scan";            sudo -n nmap -sN -F -n --max-retries 1 "$victim" >/dev/null 2>&1
echo "[NIDS] FIN scan";             sudo -n nmap -sF -F -n --max-retries 1 "$victim" >/dev/null 2>&1
echo "[NIDS] ACK scan";             sudo -n nmap -sA -F -n --max-retries 1 "$victim" >/dev/null 2>&1
echo "[NIDS] UDP scan";             sudo -n nmap -sU -p 7,9,13,19,49,53,67,68,69,111,123,135,137,138,139,161,162,445,500,514,520,631,1900,4500,5353 -n --max-retries 1 --host-timeout 60s "$victim" >/dev/null 2>&1
echo "[NIDS] service/version scan"; sudo -n nmap -sV -F -n --version-light --max-retries 1 --host-timeout 90s "$victim" >/dev/null 2>&1
echo "[NIDS] SMB enumeration";      smbclient -L "//$victim" -N >/dev/null 2>&1 || true
echo "[NIDS] SNMP wrong community"; timeout 12 snmpwalk -v2c -c public -t 2 -r 1 "$r1" 1.3.6.1.2.1.1 >/dev/null 2>&1 || true
echo "[NIDS] SSH auth burst"
printf 'labadmin\n' > /tmp/opencode-userdb.txt
python3 -c "open('/tmp/opencode-passdb.txt','w').write('\n'.join('Zz%d!q'%i for i in range(1,13))+'\n')"
timeout 100 sudo -n nmap -p22 -n --script ssh-brute \
  --script-args userdb=/tmp/opencode-userdb.txt,passdb=/tmp/opencode-passdb.txt,ssh-brute.timeout=6s \
  "$r1" >/dev/null 2>&1

echo "[HIDS] account discovery";  run_win 'net user && net localgroup administrators' 'net user/localgroup'
echo "[HIDS] scheduled task";     run_win 'schtasks /create /tn LabTestTask /tr "cmd.exe /c echo labtest" /sc once /st 23:59 /f' 'schtasks create'
echo "[HIDS] registry Run key";   run_win 'reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" /v LabTest /t REG_SZ /d "C:\Users\Public\labtest\labtest.exe" /f' 'reg add Run\LabTest'
b64=$(python3 -c "import base64;print(base64.b64encode('Write-Output lab-encoded-test'.encode('utf-16le')).decode())")
echo "[HIDS] encoded PowerShell"; run_win "powershell -NoProfile -EncodedCommand $b64" 'encoded powershell'

echo "Waiting 25 s for Filebeat/Wazuh ingestion..."
sleep 25

count() { # index-pattern, JSON query
  curl -sf --noproxy '*' -u "elastic:$ELASTIC_PASSWORD" -H 'Content-Type: application/json' \
    "$es/$1/_count" -d "{\"query\":$2}" 2>/dev/null | grep -o '"count":[0-9]*' | cut -d: -f2 || echo '?'
}
since="{\"range\":{\"@timestamp\":{\"gte\":\"$T\"}}}"
echo
echo "NIDS detections since $T (Suricata):"
for sid in 900001 900002 900003 900004 900005 900006 900007 900009 900010 900011; do
  n=$(count 'suricata-*' "{\"bool\":{\"must\":[{\"term\":{\"alert.signature_id\":$sid}},$since]}}")
  printf '  %s  %s\n' "$sid" "${n:-0}"
done
echo "HIDS detections since $T (Wazuh):"
for rid in 100103 100104 100105 100106; do
  n=$(count 'wazuh-elk-*' "{\"bool\":{\"must\":[{\"term\":{\"rule.id\":\"$rid\"}},$since]}}")
  printf '  %s  %s\n' "$rid" "${n:-0}"
done

echo "Cleanup of lab artefacts..."
run_win 'schtasks /delete /tn LabTestTask /f' 'delete task'
run_win 'reg delete "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" /v LabTest /f' 'delete Run key'
rm -f /tmp/opencode-userdb.txt /tmp/opencode-passdb.txt
echo "Done."
