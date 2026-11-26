#!/usr/bin/env bash
# alerting-init.sh — provision Kibana alerting (idempotent).
#
# Creates one server-log connector and the two lab rules from alerting/rules/.
# No external SMTP or webhook is needed: with SMTP_HOST/WEBHOOK_URL empty in
# .env, notifications are written to the Kibana container log and to the
# .internal.alerts-stack-* index.
set -euo pipefail
cd "$(dirname "$0")/.."

[ -f .env ] || { echo "!! .env missing" >&2; exit 1; }
set -a; . ./.env; set +a
: "${ELASTIC_PASSWORD:?set ELASTIC_PASSWORD in .env}"
if grep -Fqx "ELASTIC_PASSWORD=$ELASTIC_PASSWORD" .env.example; then
  echo "!! ELASTIC_PASSWORD is still the example placeholder" >&2
  exit 1
fi

KB="http://127.0.0.1:${KIBANA_PORT:-5602}"
kapi() { curl -sf -u "elastic:$ELASTIC_PASSWORD" -H 'kbn-xsrf: true' "$@"; }

# 1. Server-log connector (no secret, no external destination).
cid=$(kapi "$KB/api/actions/connectors" | python3 -c '
import sys, json
print(next((x["id"] for x in json.load(sys.stdin) if x["name"] == "lab-server-log"), ""))')
if [ -z "$cid" ]; then
  cid=$(curl -sf -u "elastic:$ELASTIC_PASSWORD" -H 'kbn-xsrf: true' \
    -H 'Content-Type: application/json' -X POST "$KB/api/actions/connector" \
    -d '{"name":"lab-server-log","connector_type_id":".server-log","config":{}}' |
    python3 -c 'import sys,json; print(json.load(sys.stdin)["id"])')
  echo "OK: created server-log connector $cid"
else
  echo "OK: server-log connector already exists"
fi

# 2. Rules: create if missing, otherwise update in place.
body=$(mktemp)
trap 'rm -f "$body"' EXIT
for rule_file in alerting/rules/*.json; do
  name=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["name"])' "$rule_file")
  existing=$(kapi "$KB/api/alerting/rules/_find" | python3 -c '
import sys, json
print(next((x["id"] for x in json.load(sys.stdin).get("data", []) if x["name"] == sys.argv[1]), ""))' "$name")

  python3 - "$rule_file" "$cid" > "$body" <<'PY'
import json, sys
rule = json.load(open(sys.argv[1]))
for action in rule["actions"]:
    if action.get("id") == "__CONNECTOR_ID__":
        action["id"] = sys.argv[2]
json.dump(rule, sys.stdout)
PY

  if [ -n "$existing" ]; then
    python3 - "$body" <<'PY'
import json, sys
p = sys.argv[1]
rule = json.load(open(p))
for key in ("rule_type_id", "consumer", "enabled", "tags"):
    rule.pop(key, None)
json.dump(rule, open(p, "w"))
PY
    curl -sf -u "elastic:$ELASTIC_PASSWORD" -H 'kbn-xsrf: true' \
      -H 'Content-Type: application/json' -X PUT "$KB/api/alerting/rule/$existing" \
      -d @"$body" > /dev/null
    echo "OK: updated rule '$name'"
  else
    curl -sf -u "elastic:$ELASTIC_PASSWORD" -H 'kbn-xsrf: true' \
      -H 'Content-Type: application/json' -X POST "$KB/api/alerting/rule" \
      -d @"$body" > /dev/null
    echo "OK: created rule '$name'"
  fi
done

echo "OK: verify with GET $KB/api/alerting/rules/_find"
