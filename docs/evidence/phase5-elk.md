# Phase 5 — ELK pipeline (verified 2026-11-26)

## Stack

| Service | Version | Host bindings | State |
|---|---|---|---|
| Elasticsearch | 8.19.0 | `192.168.29.129:9201`, `127.0.0.1:9201` | healthy, single node |
| Kibana | 8.19.0 | `192.168.29.129:5602`, `127.0.0.1:5602` | API 200, `available` |
| Filebeat | 8.19.0 | none | running, connected to ES |

Compose project `hids-nids-elk` (`docker-compose.elk.yml`) is separate from the
Wazuh project. **No Logstash component exists.** Nothing is published on
`0.0.0.0`; only the lab IP and loopback are bound.

## Heap caps (logged actual values)

- Elasticsearch: `heap_max_in_bytes = 1073741824` (1024 MiB), from
  `ES_JAVA_OPTS=-Xms1024m -Xmx1024m`.
- Wazuh indexer: `OPENSEARCH_JAVA_OPTS=-Xms1024m -Xmx1024m`, confirmed in the
  running JVM's `/proc/1/cmdline`.

Elasticsearch health is `yellow` — expected for one node with the default
replica count; not an error.

## Filebeat routing (no Logstash)

Two `filestream` inputs with `ndjson` parsing, selected by `event.dataset`:

| Input | Mount | Target index |
|---|---|---|
| `/var/log/suricata/eve.json` | bind mount of host Suricata log | `suricata-%{+yyyy.MM.dd}` |
| `/var/ossec/logs/alerts/alerts.json` | read-only Wazuh named volume | `wazuh-elk-%{+yyyy.MM.dd}` |

Documents in Elasticsearch at capture time:

```
suricata-2026.11.26   1110 docs  | event.dataset: suricata.eve
wazuh-elk-2026.11.26  3244 docs  | event.dataset: wazuh.alert
```

Custom Suricata SIDs are searchable in ES: 900001 ×5, 900002 ×1, 900003 ×1.
Kibana data views `suricata-*` and `wazuh-elk-*` exist with time field
`@timestamp` (confirmed with an individual GET; the list endpoint omits it).

## Security / secrets

- ES security on, HTTP TLS off (lab-only, loopback + lab IP bindings).
- Kibana authenticates as `kibana_system`; `scripts/elk-init.sh` syncs that
  password with `ELASTIC_PASSWORD` via the ES security API (P22).
- `KIBANA_ENCRYPTION_KEY` is a locally generated 32-character value in the
  git-ignored `.env`, mapped to Kibana's
  `XPACK_ENCRYPTEDSAVEDOBJECTS_ENCRYPTIONKEY` /
  `XPACK_REPORTING_ENCRYPTIONKEY` so alerting APIs are enabled (P21).
- Rendered `elk/config/filebeat.yml` is mode 600 and git-ignored.
- After the checks below, the example passwords still present in `.env` were
  rotated (P24): new `ELASTIC_PASSWORD` → ES HTTP 200, old value → HTTP 401;
  all three ELK containers were re-created and `filebeat.yml` re-rendered.
  `scripts/elk-init.sh` now rejects example placeholders.

## Resource use

ES 1.7 GiB RSS, Kibana 690 MiB, Filebeat 117 MiB; Wazuh indexer 1.49 GiB,
manager 467 MiB, dashboard 162 MiB. Host: ~7.0 GiB used / 11 GiB, ~4.3 GiB
available. Disk 58 GB free.

## Related files

- `docker-compose.elk.yml`, `elk/filebeat.yml.tpl`, `scripts/elk-init.sh`
- `docs/evidence/phase5-elk-checks.txt` (raw command output)
- `docs/problems.md` P21 (Kibana encryption key), P22 (`kibana_system`),
  P23 (data-view API shape)
