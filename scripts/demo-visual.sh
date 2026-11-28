#!/usr/bin/env bash
# demo-visual.sh — start every lab tool and open the four demo dashboards.
#
# Run from the Kali DESKTOP session (DISPLAY must be set), not over plain SSH,
# so xdg-open can show the browser tabs on screen:
#
#   ./scripts/demo-visual.sh
#
# Credentials are in the git-ignored .env; they are never printed here.
set -uo pipefail
cd "$(dirname "$0")/.."

# 1) Ensure the three compose projects and Suricata are up
sudo -n docker compose up -d
sudo -n docker compose -f docker-compose.elk.yml up -d
sudo -n docker compose -f docker-compose.monitoring.yml up -d
sudo -n systemctl start suricata

# 2) Ensure the two Kibana alert rules exist
./scripts/alerting-init.sh

# 3) Wait until the four UIs answer
for i in $(seq 1 60); do
  curl -skf -o /dev/null https://127.0.0.1/ &&
  curl -sf  -o /dev/null http://127.0.0.1:5602/api/status &&
  curl -sf  -o /dev/null http://127.0.0.1:3000/api/health &&
  curl -sf  -o /dev/null http://127.0.0.1:9090/-/ready && break
  sleep 2
done

# 4) Open the visual demo tabs
for u in \
  "https://192.168.29.129/" \
  "http://127.0.0.1:5602/" \
  "http://127.0.0.1:3000/d/enit-lab-overview" \
  "http://127.0.0.1:9090/targets"
do
  xdg-open "$u" >/dev/null 2>&1 &
  sleep 2
done

echo "Demo dashboards opened."
echo "Wazuh: admin / WAZUH_INDEXER_PASSWORD (see .env)"
echo "Kibana: elastic / ELASTIC_PASSWORD (see .env)"
echo "Grafana: GRAFANA_ADMIN_USER / GRAFANA_ADMIN_PASSWORD (see .env)"
echo "Prometheus: no login"
echo "To generate live events, run ./scripts/demo.sh in another terminal."
