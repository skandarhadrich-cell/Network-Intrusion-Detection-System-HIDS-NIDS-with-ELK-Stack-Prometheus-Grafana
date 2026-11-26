#!/usr/bin/env bash
# suricata-deploy.sh — install the lab's Suricata configuration and local rules.
# Idempotent. Does not touch any network address, route or firewall rule.
set -euo pipefail

cd "$(dirname "$0")/.."
YAML=/etc/suricata/suricata.yaml
BAK=/etc/suricata/suricata.yaml.labbak

if ! command -v sudo >/dev/null; then SUDO=""; else SUDO="sudo -n"; fi
[ -r "$YAML" ] || { echo "!! $YAML missing — install suricata first" >&2; exit 1; }

[ -f "$BAK" ] || $SUDO cp -p "$YAML" "$BAK"

$SUDO python3 - "$YAML" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()

home = ('    HOME_NET: "[192.168.29.0/24,192.168.56.0/24,'
        '10.0.0.0/24,1.1.1.1/32,2.2.2.2/32,3.3.3.3/32]"')
s = s.replace('    HOME_NET: "[192.168.0.0/16,10.0.0.0/8,172.16.0.0/12]"', home)

s = s.replace('    EXTERNAL_NET: "!$HOME_NET"', '    EXTERNAL_NET: "any"')

# local rules live outside the updater-managed rule directory
needle = 'rule-files:\n  - suricata.rules\n'
if needle in s and '/etc/suricata/rules/local.rules' not in s:
    s = s.replace(needle, needle + '  - /etc/suricata/rules/local.rules\n')

# explicit promiscuous capture on eth0 (af-packet section only)
i = s.find('\naf-packet:\n')
if i != -1:
    j = s.find('\n  - interface: eth0\n', i)
    if j != -1:
        k = s.find('\n  - interface:', j + 5)
        block = s[j:k if k != -1 else len(s)]
        if 'disable-promisc:' not in block:
            anchor = '    cluster-type: cluster_flow\n'
            a = s.find(anchor, j)
            if a != -1:
                a += len(anchor)
                s = s[:a] + '    disable-promisc: no\n' + s[a:]

open(p, 'w').write(s)
PY

$SUDO install -o root -g root -m 0644 suricata/rules/local.rules \
  /etc/suricata/rules/local.rules

echo ">> validating configuration (this loads the full rule set)"
$SUDO suricata -T -c "$YAML" 2>&1 | tail -6

$SUDO systemctl enable --now suricata >/dev/null 2>&1
sleep 5
echo ">> suricata: $($SUDO systemctl is-active suricata)"
$SUDO suricata -c "$YAML" --dump-config 2>/dev/null |
  grep -E '^(vars\.address-groups\.HOME_NET|vars\.address-groups\.EXTERNAL_NET|af-packet\.0\.interface|af-packet\.0\.disable-promisc)' |
  sed 's/^/   /'
echo "OK: config + rules deployed (original saved at $BAK)"
