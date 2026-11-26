# Phase 6 — Prometheus + Grafana (verified 2026-11-26)

## Stack

| Service | Version | Exposure |
|---|---|---|
| Prometheus | 3.16.0 | `192.168.29.129:9090`, `127.0.0.1:9090`; 7-day retention |
| Grafana | 13.2.7 | `192.168.29.129:3000`, `127.0.0.1:3000` |
| node-exporter | 1.13.1 | internal only, host `/proc`/`/sys`/`/` read-only mounts |
| snmp-exporter | 0.31.0 | internal only, rendered `snmp.yml` (community from `.env`) |
| blackbox-exporter | 0.29.1 | internal only, `tcp_connect` prober |

Separate compose project `hids-nids-monitoring`. Only Prometheus and Grafana
are published, on the lab IP and loopback — never `0.0.0.0`. Grafana admin
credentials come from `.env` (rotated in P24); no secret is committed. Rendered
`monitoring/config/snmp.yml` is mode 600 and git-ignored.

## Verified targets — 13/13 up

- `prometheus` self, `node` (Kali host), `snmp` ×3, `blackbox-tcp` ×8.
- SNMP: R1 `192.168.29.20`, R2 `2.2.2.2`, R3 `3.3.3.3` — all up; 17
  `ifInOctets` and 17 `ifDescr` series (FastEthernet0/0, 0/1, 1/0, 2/0,
  Loopback0, Null0 on R1).
- TCP probes: Wazuh dashboard 443, Wazuh indexer 9200, Elasticsearch 9201,
  Wazuh API 55000, Kibana 5602, Prometheus 9090, Grafana 3000, R1 SSH 22 —
  all `probe_success = 1`. Probes are TCP-only (no credentials), so they show
  reachability, not authenticated health; the Phase 3/5 checks remain the
  authority for that.

**Observed, cause unconfirmed**: R1 `1.1.1.1` answers ICMP but times out for
SNMP; R1 is therefore scraped at `192.168.29.20` (P28).

## Grafana provisioning

- Datasource `Prometheus` (uid `prometheus`) → `http://prometheus:9090`.
- Dashboard `enit-lab-overview` (6 panels): Kali available RAM, CPU idle %,
  root filesystem free, router interface receive rate, TCP probe success,
  scrape targets up.
- Health API 200; dashboard and datasource verified through the Grafana API.

Router-to-router detail is still out of scope for these aggregate SNMP
counters; OSPF/QoS evidence must come from GNS3 link captures.

## Resource use

Prometheus 35 MiB, Grafana 275 MiB, node-exporter 28 MiB, snmp-exporter 9 MiB,
blackbox-exporter 12 MiB. Host: ~7.1 GiB used / 11 GiB, ~4.2 GiB available.

## Related files

- `docker-compose.monitoring.yml`, `scripts/monitoring-init.sh`
- `monitoring/prometheus/prometheus.yml`, `monitoring/snmp/snmp.yml.tpl`,
  `monitoring/blackbox/blackbox.yml`
- `monitoring/grafana/datasources/datasource.yml`,
  `monitoring/grafana/dashboards/{provider.yml,lab-overview.json}`
- `docs/evidence/phase6-monitoring-checks.txt` (raw output)
- `docs/problems.md` P25–P28 (version/config mismatches, R1 loopback SNMP)
