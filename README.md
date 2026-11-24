# HIDS/NIDS Monitoring Platform — ENIT GRS & Cloud Monitoring (Theme 1)

Network + host intrusion detection and monitoring lab on a VMware/GNS3 topology,
built as a university project (ENIT, 3rd year Telecommunications).

## Lab at a glance

| Role | Tool | Where |
|---|---|---|
| NIDS | Suricata (EVE JSON) | Kali, `eth0` promiscuous |
| HIDS | Wazuh single-node Docker stack + agents | Kali (stack), Kali + Windows (agents) |
| Traffic KPI pipeline | tshark → JSON → Filebeat → Elasticsearch → Kibana | Kali |
| Suricata pipeline | EVE JSON → Filebeat (Suricata module) → Elasticsearch → Kibana | Kali |
| Network/SNMP | Prometheus + snmp_exporter + Grafana | Kali |
| Attacks | nmap, Hydra, Atomic Red Team | Kali → lab IPs only |

## Addressing (VMnet8 NAT, `192.168.29.0/24`)

| Host | Address |
|---|---|
| VMware host adapter | `192.168.29.1` |
| NAT gateway + DNS | `192.168.29.2` |
| R1 `f0/0` | `192.168.29.20` |
| Windows victim | `192.168.29.21` (static, no gateway, no DNS) |
| Kali `eth0` | `192.168.29.129` (DHCP) |
| VMware DHCP | server `.254`, pool `.128–.253` |

Router interlinks: `10.0.12.0/30` (R1–R2), `10.0.23.0/30` (R2–R3),
`10.0.13.0/30` (R1–R3). Loopbacks `1.1.1.1`, `2.2.2.2`, `3.3.3.3`.

> Containment is **policy-based, not topological**: attacks target only `.20` and
> `.21`; routers carry no default route; the victim has no gateway; no NAT or
> masquerade rules exist for lab traffic; nothing is bridged to the physical LAN.
> See `docs/brief.md` §2/§4 and `docs/ip-plan.md`.

## Repository layout

```
docker-compose.yml     # Phase 3 (Wazuh) and Phase 5 (ELK)
.env.example           # template — copy to .env, never commit .env
suricata/              # suricata.yaml, custom rules, ET Open
filebeat/              # filebeat.yml, Suricata module, tshark JSON input
prometheus/            # prometheus.yml, snmp.yml (generated), snmp_exporter
grafana/               # provisioning: datasources, dashboards
wazuh/                 # stack overrides, custom rules, agent config
scripts/               # check-lab.sh and helpers
docs/                  # runbook, problems, ip-plan, brief, evidence
```

## Status

| Phase | State |
|---|---|
| 1. Foundations | Docker ✅, project tree ✅, connectivity ⏳ (GNS3 not built) |
| 2. Topology & IOS services | ⏳ |
| 3. Wazuh | ⏳ |
| 4. Suricata | ⏳ |
| 5. ELK pipeline | ⏳ |
| 6. Prometheus + Grafana | ⏳ |
| 7. Attacks | ⏳ |
| 8. QoS | ⏳ |
| 9. Alerting + demo | ⏳ |
| 10. Documentation | ⏳ |

## Quick checks

```bash
./scripts/check-lab.sh          # interfaces, docker, lab reachability
docker compose version
```
