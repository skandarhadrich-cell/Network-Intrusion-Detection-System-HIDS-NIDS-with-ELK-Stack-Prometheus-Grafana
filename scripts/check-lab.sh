#!/usr/bin/env bash
# check-lab.sh — read-only health check for the HIDS/NIDS lab.
# Never targets the Windows host (.56.1), the NAT gateway (.29.2),
# the VBox DHCP server (.56.100) or the VMware DHCP server (.29.254).
set -uo pipefail

LAB_NET="192.168.29.0/24"
HOSTONLY_NET="192.168.56.0/24"
R1="192.168.29.20"
R1_HOSTONLY="192.168.56.2"
WIN="192.168.56.21"
GW="192.168.29.2"
IFACE="eth0"
DISPATCHER="/etc/NetworkManager/dispatcher.d/90-lab-routes"

ok()   { printf '  \033[32mOK\033[0m   %s\n' "$*"; }
warn() { printf '  \033[33mWARN\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31mFAIL\033[0m %s\n' "$*"; }

echo "== Interfaces =="
ip -br addr show "$IFACE" || bad "$IFACE missing"
if ip -br addr show "$IFACE" | grep -q "192.168.29.129"; then
  ok "Kali address 192.168.29.129/24 (expected DHCP lease)"
else
  warn "Kali address changed — update docs/ip-plan.md and every hardcoded URL"
fi

echo "== Default route (must stay on the NAT gateway) =="
if ip route show default | grep -q "via $GW"; then ok "default via $GW"; else bad "default route not via $GW"; fi

echo "== Lab routes (reinstalled by NetworkManager dispatcher) =="
for net in "10.0.0.0/24" "$HOSTONLY_NET" "2.2.2.2/32" "3.3.3.3/32"; do
  if ip route show "$net" | grep -q "via $R1"; then
    ok "$net via $R1"
  else
    warn "$net missing — run: sudo $DISPATCHER $IFACE up"
  fi
done
if [ -x "$DISPATCHER" ]; then
  ok "dispatcher installed (routes survive reboot / NM reload)"
else
  warn "dispatcher missing — install scripts/networkmanager/90-lab-routes into /etc/NetworkManager/dispatcher.d/"
fi

echo "== Docker =="
if systemctl is-active --quiet docker; then ok "docker active ($(docker --version 2>/dev/null | cut -d, -f1))"; else bad "docker not running"; fi
if docker compose version >/dev/null 2>&1; then ok "$(docker compose version)"; else warn "docker compose not usable in this shell (group not refreshed?)"; fi

echo "== Wazuh stack (Phase 3) =="
REPO="$(cd "$(dirname "$0")/.." && pwd)"
if docker info >/dev/null 2>&1; then DC="docker compose"; else DC="sudo -n docker compose"; fi
running=$($DC -f "$REPO/docker-compose.yml" ps --status running --services 2>/dev/null | sort | tr '\n' ' ')
if [ "$running" = "wazuh.dashboard wazuh.indexer wazuh.manager " ]; then
  ok "manager + indexer + dashboard running"
else
  bad "containers running: ${running:-none} (expected all three)"
fi
if [ -f "$REPO/.env" ]; then
  idx_health=$(
    set -a; . "$REPO/.env"; set +a
    curl -sk --max-time 5 -u "admin:$WAZUH_INDEXER_PASSWORD" \
      "https://127.0.0.1:${WAZUH_INDEXER_PORT:-9200}/_cluster/health" 2>/dev/null |
      grep -o '"status":"[a-z]*"' | cut -d'"' -f4
  )
  [ "$idx_health" = "green" ] && ok "indexer cluster health: green" || bad "indexer health: ${idx_health:-unreachable}"
else
  warn ".env missing — cannot query the indexer"
fi
agents=$($DC -f "$REPO/docker-compose.yml" exec -T wazuh.manager /var/ossec/bin/agent_control -l 2>/dev/null | grep "Active" | grep -vc "server")
[ "${agents:-0}" -ge 1 ] && ok "$agents active agent(s)" || warn "no active agents enrolled"
$DC -f "$REPO/docker-compose.yml" exec -T wazuh.manager /var/ossec/bin/agent_control -l 2>/dev/null |
  awk -F'Name: |, IP|, Active' '/Active/ && !/server/{print "       "$2}' | sed 's/^/  /'
wrules=$($DC -f "$REPO/docker-compose.yml" exec -T wazuh.manager \
  grep -c 'id="1001' /var/ossec/etc/rules/local_rules.xml 2>/dev/null | tr -d '\r')
[ "${wrules:-0}" -eq 7 ] && ok "lab Wazuh rules loaded: 100100–100106" \
  || warn "lab Wazuh rules loaded: ${wrules:-0} (expected 7) — restart wazuh.manager"

echo "== ELK pipeline (Phase 5) =="
ELK_COMPOSE="$REPO/docker-compose.elk.yml"
elk_running=$($DC -f "$ELK_COMPOSE" ps --status running --services 2>/dev/null | sort | tr '\n' ' ')
if [ "$elk_running" = "elasticsearch filebeat kibana " ]; then
  ok "elasticsearch + filebeat + kibana running"
else
  warn "ELK containers running: ${elk_running:-none} (expected all three)"
fi
if [ -f "$REPO/.env" ]; then (
  set -a; . "$REPO/.env"; set +a
  es_health=$(curl -sf --max-time 5 -u "elastic:$ELASTIC_PASSWORD" \
    "http://127.0.0.1:${ELASTICSEARCH_PORT:-9201}/_cluster/health" 2>/dev/null |
    grep -o '"status":"[a-z]*"' | cut -d'"' -f4)
  if [ "$es_health" = "green" ] || [ "$es_health" = "yellow" ]; then
    ok "Elasticsearch health: $es_health (yellow = single-node, expected)"
  else
    bad "Elasticsearch health: ${es_health:-unreachable}"
  fi
  for pat in suricata-* wazuh-elk-*; do
    n=$(curl -sf --max-time 5 -u "elastic:$ELASTIC_PASSWORD" \
      "http://127.0.0.1:${ELASTICSEARCH_PORT:-9201}/${pat}/_count" 2>/dev/null |
      grep -o '"count":[0-9]*' | cut -d: -f2)
    [ -n "$n" ] && ok "$pat docs: $n" || warn "$pat index missing/empty"
  done
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 \
    "http://127.0.0.1:${KIBANA_PORT:-5602}/api/status" 2>/dev/null)
  [ "$code" = "200" ] && ok "Kibana API HTTP 200" || warn "Kibana API HTTP ${code:-000}"
); else
  warn ".env missing — cannot query ELK"
fi

echo "== Lab reachability (lab IPs only) =="
for target in "$R1" "$R1_HOSTONLY" "$WIN"; do
  if ping -c1 -W1 "$target" >/dev/null 2>&1; then ok "$target reachable"; else warn "$target unreachable (topology up? VM powered on?)"; fi
done

echo "== QoS overlay links (SW12/SW23) =="
for target in 10.0.0.14 10.0.0.18; do
  if ping -c1 -W1 "$target" >/dev/null 2>&1; then ok "QoS link end $target reachable (OSPF cost 1 path)"; else warn "QoS link end $target unreachable — check SW12/SW23 and router Fa ports"; fi
done

echo "== Suricata (Phase 4) =="
if systemctl is-active --quiet suricata 2>/dev/null; then
  ok "suricata active ($(suricata -V 2>/dev/null | awk '{print $3}'))"
else
  warn "suricata not running"
fi
if [ -r /etc/suricata/suricata.yaml ] && grep -q '/etc/suricata/rules/local.rules' /etc/suricata/suricata.yaml 2>/dev/null; then
  ok "lab config + local.rules deployed"
else
  warn "lab config not deployed — run scripts/suricata-deploy.sh"
fi
if [ -r /etc/suricata/rules/local.rules ]; then
  sids=$(grep -c 'sid:9000' /etc/suricata/rules/local.rules 2>/dev/null)
  [ "${sids:-0}" -eq 10 ] && ok "local rules deployed: $sids SIDs (900001–900007, 900009–900011)" \
    || warn "local rules SIDs: ${sids:-0} (expected 10) — run scripts/suricata-deploy.sh"
else
  warn "/etc/suricata/rules/local.rules missing"
fi
if sudo -n test -s /var/log/suricata/eve.json 2>/dev/null || test -s /var/log/suricata/eve.json 2>/dev/null; then
  ok "EVE JSON present"
else
  warn "eve.json missing/empty"
fi
promisc=$(ip -d link show "$IFACE" 2>/dev/null | grep -oE 'promiscuity [0-9]+' | awk '{print $2}')
[ "${promisc:-0}" -gt 0 ] && ok "promiscuity=$promisc on $IFACE" || warn "no promiscuity on $IFACE"

echo "== Promiscuous capability (tshark) =="
if command -v tshark >/dev/null; then
  ok "tshark $(tshark --version 2>/dev/null | head -1 | awk '{print $3}')"
else
  warn "tshark missing"
fi

echo "== Monitoring (Phase 6) =="
MON_COMPOSE="$REPO/docker-compose.monitoring.yml"
mon_running=$($DC -f "$MON_COMPOSE" ps --status running --services 2>/dev/null | sort | tr '\n' ' ')
if [ "$mon_running" = "blackbox-exporter grafana node-exporter prometheus snmp-exporter " ]; then
  ok "prometheus + grafana + 3 exporters running"
else
  warn "monitoring containers running: ${mon_running:-none} (expected all five)"
fi
tgt=$(curl -sf --max-time 5 http://127.0.0.1:9090/api/v1/targets 2>/dev/null |
  python3 -c 'import sys,json; print(sum(1 for t in json.load(sys.stdin)["data"]["activeTargets"] if t["health"]=="up"))' 2>/dev/null)
[ -n "$tgt" ] && [ "$tgt" -ge 13 ] && ok "Prometheus targets up: $tgt/13" || warn "Prometheus targets up: ${tgt:-unreachable} (expected 13)"
gcode=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:3000/api/health 2>/dev/null)
[ "$gcode" = "200" ] && ok "Grafana API HTTP 200" || warn "Grafana API HTTP ${gcode:-000}"

echo "== Alerting (Phase 9) =="
if [ -f "$REPO/.env" ]; then (
  set -a; . "$REPO/.env"; set +a
  enabled_rules=$(curl -sf --max-time 5 -u "elastic:$ELASTIC_PASSWORD" \
    "http://127.0.0.1:${KIBANA_PORT:-5602}/api/alerting/rules/_find" 2>/dev/null |
    python3 -c 'import sys,json; print(sum(1 for r in json.load(sys.stdin).get("data",[]) if r.get("enabled")))' 2>/dev/null)
  [ "$enabled_rules" = "2" ] && ok "Kibana alert rules enabled: $enabled_rules" || warn "Kibana alert rules enabled: ${enabled_rules:-unreachable} (expected 2)"
); else
  warn ".env missing — cannot query Kibana alerting"
fi

echo "== Disk / RAM =="
df -h / | awk 'NR==2{printf "  disk: %s used of %s (%s)\n",$3,$2,$5}'
free -h | awk '/^Mem:/{printf "  ram : %s used of %s, %s available\n",$3,$2,$7}'

echo "== Evidence =="
ls -1 "$(dirname "$0")/../docs/evidence" 2>/dev/null | sed 's/^/  /' || warn "docs/evidence missing"
