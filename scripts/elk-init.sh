#!/usr/bin/env bash
# elk-init.sh — render Filebeat secrets and prepare Elasticsearch/Kibana.
# Idempotent; run before `docker compose -f docker-compose.elk.yml up -d`
# (and again afterwards to sync kibana_system / create Kibana data views).
set -euo pipefail

cd "$(dirname "$0")/.."
[ -f .env ] || { echo "!! .env missing (copy .env.example first)" >&2; exit 1; }
set -a; . ./.env; set +a
: "${ELASTIC_PASSWORD:?set ELASTIC_PASSWORD in .env}"
: "${KIBANA_ENCRYPTION_KEY:?set KIBANA_ENCRYPTION_KEY in .env}"
[ "${#KIBANA_ENCRYPTION_KEY}" -ge 32 ] || {
  echo "!! KIBANA_ENCRYPTION_KEY must be >= 32 characters (got ${#KIBANA_ENCRYPTION_KEY})" >&2
  exit 1
}
# Refuse to run with the literal values shipped in .env.example.
for key in ELASTIC_PASSWORD GRAFANA_ADMIN_PASSWORD; do
  value=${!key:-}
  if grep -Fqx "$key=$value" .env.example; then
    echo "!! $key in .env is still the example placeholder — generate a real value" >&2
    exit 1
  fi
done
ES_URL="http://127.0.0.1:${ELASTICSEARCH_PORT:-9201}"
KB_URL="http://127.0.0.1:${KIBANA_PORT:-5602}"

# Render the Filebeat config with the password substituted. Never commit it.
mkdir -p elk/config
umask 077
python3 - <<'PY'
import os
src = open('elk/filebeat.yml.tpl').read()
dst = src.replace('__ELASTIC_PASSWORD__', os.environ['ELASTIC_PASSWORD'])
open('elk/config/filebeat.yml', 'w').write(dst)
PY
chmod 600 elk/config/filebeat.yml
echo "OK: rendered elk/config/filebeat.yml (mode 600, git-ignored)"

# Wait for Elasticsearch to answer before calling its security API.
ready=0
for _ in $(seq 1 60); do
  if curl -sf -u "elastic:$ELASTIC_PASSWORD" "$ES_URL/_cluster/health" >/dev/null 2>&1; then
    ready=1; break
  fi
  sleep 2
done
if [ "$ready" -ne 1 ]; then
  echo ".. Elasticsearch not up yet; re-run this script after 'docker compose up -d'"
  exit 0
fi

# Kibana refuses to run as `elastic`; it needs kibana_system. Use the same
# (git-ignored) lab password for that built-in user so no extra secret exists.
if curl -sf -u "elastic:$ELASTIC_PASSWORD" -X POST \
    "$ES_URL/_security/user/kibana_system/_password" \
    -H 'Content-Type: application/json' \
    -d "{\"password\":\"$ELASTIC_PASSWORD\"}" >/dev/null; then
  echo "OK: kibana_system password synced with ELASTIC_PASSWORD"
else
  echo "!! could not sync kibana_system password" >&2
fi

# Data views are convenient but not essential; idempotent and best-effort.
existing=$(curl -sf -u "elastic:$ELASTIC_PASSWORD" -H 'kbn-xsrf: true' \
  "$KB_URL/api/data_views" 2>/dev/null | grep -o '"title":"[^"]*"' | cut -d'"' -f4 || true)
for spec in 'suricata-*|suricata-logs' 'wazuh-elk-*|wazuh-elk-logs'; do
  title=${spec%%|*}; name=${spec##*|}
  if printf '%s\n' "$existing" | grep -Fxq "$title"; then
    echo "OK: Kibana data view $title already exists"
    continue
  fi
  # 8.19 uses the nested data_view object and the key `timeFieldName`.
  if curl -sf -u "elastic:$ELASTIC_PASSWORD" -X POST \
      "$KB_URL/api/data_views/data_view" \
      -H 'kbn-xsrf: true' -H 'Content-Type: application/json' \
      -d "{\"data_view\":{\"title\":\"$title\",\"name\":\"$name\",\"timeFieldName\":\"@timestamp\"}}" >/dev/null; then
    echo "OK: created Kibana data view $title"
  else
    echo ".. data view $title not created yet (Kibana still starting?)"
  fi
done
