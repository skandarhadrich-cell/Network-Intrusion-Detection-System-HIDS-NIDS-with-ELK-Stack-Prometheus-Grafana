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
| R1 `Fa1/0` | `192.168.29.20` |
| Kali `eth0` | `192.168.29.129` (DHCP) |
| VMware DHCP | server `.254`, pool `.128–.253` |

Victim segment (VirtualBox Host-Only, `192.168.56.0/24`): R1 `Fa2/0` `.2`,
FLARE-VM Adapter 2 `.21` (static, no gateway, no DNS). Host `.1` and VBox DHCP
`.100` are never targets.

Router interlinks: `10.0.0.0/30` (R1–R2), `10.0.0.4/30` (R2–R3),
`10.0.0.8/30` (R1–R3). Loopbacks `1.1.1.1`, `2.2.2.2`, `3.3.3.3`.

> Containment is **policy-based, not topological**: attacks target only `.20` and
> `.21`; routers carry no default route; the victim's lab adapter has no gateway;
> no NAT or masquerade rules exist for lab traffic; nothing is bridged to the
> physical LAN. **Deviation:** the FLARE-VM keeps its VirtualBox NAT adapter, so
> the victim itself is *not* internet-contained. See `docs/brief.md` §2/§4 and
> `docs/ip-plan.md`.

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
| 1. Foundations | ✅ |
| 2. Topology & IOS services | ✅ |
| 3. Wazuh | ✅ stack + Kali agent 001 + Windows agent 003 (Sysmon + FIM) |
| 4. Suricata | ✅ 8.0.8 + ET Open + 3 lab rules (all fired) |
| 5. ELK pipeline | ✅ ES/Kibana 8.19.0 + Filebeat (no Logstash); both indices populated |
| 6. Prometheus + Grafana | ✅ 13/13 targets up, Grafana dashboard provisioned |
| 7. Attacks | ✅ lab-only recon + brute-force/FIM/discovery; Suricata + Wazuh + ES alerts verified |
| 8. QoS | ✅ marking + LLQ on R1/R2/R3, CLI counters + Kali DSCP verified (GNS3 link capture not available — documented limitation) |
| 9. Alerting + demo | ✅ Kibana server-log rules firing, 7-panel dashboard, 10-min lab-only demo script |
| 10. Documentation | ✅ architecture diagrams, KPI/results table, report-ready notes |

## Final deliverables

- `docs/architecture.md` — topology and telemetry diagrams, repository map.
- `docs/final-report.md` — verified KPIs, requirements traceability,
  verified facts vs assumptions, limitations and evidence index.
- `docs/report-notes.md` — report-ready narrative following brief §4 structure.
- `docs/runbook.md` — all reproducible commands; `docs/problems.md` — P1–P31.

## Visual demo (professor run-through)

From the Kali **desktop** session (so browser tabs appear on screen):

```bash
./scripts/demo-visual.sh
```

It brings up all three compose projects and Suricata, provisions the Kibana
alert rules, waits for the four UIs, and opens Wazuh, Kibana, Grafana
(`enit-lab-overview`) and Prometheus targets in browser tabs. Logins are in
the git-ignored `.env` and are never printed. Run `./scripts/demo.sh` in a
second terminal to generate live events while the dashboards are open.

## Wazuh quickstart (Phase 3)

```bash
cp .env.example .env && chmod 600 .env   # set the WAZUH_* passwords
./scripts/wazuh-init.sh                  # hashes + TLS material (git-ignored)
sudo docker compose up -d
./scripts/wazuh-post-up.sh               # fix shared-group ownership
```

Dashboard: `https://192.168.29.129/` — user `admin`, password
`WAZUH_INDEXER_PASSWORD` from `.env`. API: `https://192.168.29.129:55000`.
Indexer: `https://192.168.29.129:9200`. Ports are never bound to `0.0.0.0`.

Windows victim agent: run `scripts/windows/install-wazuh-agent.ps1` as
Administrator inside the FLARE-VM (pinned to 4.13.0, joins the `windows` group).

## Quick checks

```bash
./scripts/check-lab.sh          # interfaces, routes, docker, Wazuh stack, reachability
sudo docker compose ps
```
