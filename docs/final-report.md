# Final report — verified results and KPIs (2026-11-28)

This document consolidates only values that were observed and recorded in
`docs/evidence/`. Where the brief asks for a KPI that was not measured, it is
marked **not measured** rather than estimated. Narrative guidance for the
course report is in `docs/report-notes.md`; the diagrams are in
`docs/architecture.md`.

## 1. Executive summary

A lab-only HIDS/NIDS and monitoring platform was built on three canonical
compose projects: Wazuh 4.13.0 (HIDS), Suricata 8.0.8 with ET Open plus three
local SIDs (NIDS), Elasticsearch/Kibana/Filebeat 8.19.0 (log pipeline, no
Logstash), and Prometheus 3.16.0 / Grafana 13.2.7 (SNMP, node and TCP probe
monitoring). A three-router Cisco IOS topology (R1/R2/R3, OSPF 6/6 FULL) joins
the Kali NAT segment to a dedicated VirtualBox host-only victim segment. Seven
lab-only attack simulations produced both NIDS and HIDS alerts; those alerts
were shipped to Elasticsearch and also drive two Kibana alerting rules. A
ten-minute demo script reproduces the run end to end.

**Scope caveat, to be stated in the report:** containment is policy-based, not
topological. The reused FLARE-VM keeps VirtualBox NAT Adapter 1, so the victim
is **not internet-contained**. No real LAN/internet address, gateway,
infrastructure host, VM adapter, route, firewall profile or router default
route was changed. `access-list 121` was proposed but never applied.

## 2. Requirements traceability (brief §§2–5)

| Requirement | Status | Evidence |
|---|---|---|
| Reuse FLARE-VM as-is; never migrate/convert/modify its disk | ✅ | `docs/evidence/phase1b-victim-segment.md` |
| Keep Adapter 1 NAT `10.0.2.15`, Adapter 2 `192.168.56.21/24` blank gw/DNS | ✅ | same |
| Preserve VMware VMnet8 and Kali `eth0` `192.168.29.129/24`, gw `.2` | ✅ | `phase2-verification.md`, `step2-visibility-findings.md` |
| Do not connect Cloud2 to SW1 | ✅ | `phase2-verification.md` |
| OSPF triangle, no default route, no NAT/masquerade | ✅ | `R{1,2,3}-services.log`, `phase2-verification.md` |
| Attacks only to `.20`, `.56.2`, `.56.21` | ✅ | `phase7-attacks.md`, `demo-20261126T215811Z.log` (hard target gate) |
| Wazuh official single-node stack; agents 001 + 003 | ✅ | `phase3-wazuh.md`, `phase3-wazuh-windows.txt` |
| Filebeat only, no Logstash; ES + Wazuh indexer heaps 1024 MiB | ✅ | `phase5-elk.md` (actual `heap_max_in_bytes = 1073741824`) |
| Suricata 8 + ET Open; visibility wording as observed | ✅ | `phase4-suricata.md`, `step2-visibility-findings.md` |
| Prometheus/Grafana with SNMP, node and blackbox exporters | ✅ | `phase6-monitoring.md` (13/13 targets) |
| Lab-only attack simulations with NIDS + HIDS + ES alerts | ✅ | `phase7-attacks.md` |
| QoS marking + LLQ, rollback available | ✅ | `phase8-qos.md`, `scripts/ios/qos-*.cmd` |
| Email/webhook alert and 10-min demo | ⚠️ local alerting only | `phase9-alerting-demo.md`, P30 |
| Final diagrams, KPI tables, report notes | ✅ | this file, `architecture.md`, `report-notes.md` |

## 3. KPI results (brief §5)

Formulas and data sources are explicit. "Final snapshot" values were read on
2026-11-28; the phase evidence contains earlier snapshots and is the authority
for the scenario results.

| KPI | Formula | Data source | Verified result |
|---|---|---|---|
| Detection rate per attack scenario | scenarios with ≥1 matching local alert ÷ scenarios executed | `phase7-attacks.md` | **7/7 = 100%** for the lab scenarios, with detection defined as at least one lab rule/SID firing. Valid because every scenario was launched from Kali, which Suricata can see. |
| Mean time to detect (brute force) | alert time − first/last event time | Wazuh `alerts.json`, `phase7-attacks-checks.txt` | first 4625 `21:31:03.274` → rule 100102 `21:31:23.619` = **20.3 s** from first failure; **4.9 s** from last (`21:31:18.737`). Correlation rule (5 in 120 s) explains the delay. Other scenarios: **not measured** (start timestamps not logged). |
| Alerts by source and severity | document count grouped by source/level | Elasticsearch, final snapshot | Wazuh lab rules: level 8 = **153**, level 10 = **12**, level 12 = **3** (168 docs). Suricata alerts with severity: sev 3 = **172**, sev 2 = **39** (211 alert docs; `suricata-*` total **5328** docs). `wazuh-elk-*` total **3802** docs. Earlier phase snapshots: `suricata-*` 1110, `wazuh-elk-*` 3244. |
| False positives on benign traffic | lab-rule alerts ÷ benign frames in a baseline run | `step2-visibility-findings.md`, `eth0-baseline-45s.pcapng` | **Not measured numerically.** The 45 s benign baseline captured 23 frames (Kali↔internet TCP, ARP broadcasts, DHCP ACK); no counted false-positive result was recorded. Report as a limitation, not as zero. |
| Packet loss | lost ÷ sent ICMP packets | `phase8-qos.md`, `phase8-qos-checks.txt` | **0%** at baseline, under 30 ms netem, after restore and under 300-packet load; router loopbacks replied to all pings. |
| RTT / jitter (one-way delay not measured) | ping min/avg/max/mdev | `phase8-qos.md` | baseline **16.6 / 27.7 / 40.1 / 4.5 ms**; netem 30 ms **42.0 / 56.2 / 63.0 / 4.4 ms**; restored **13.2 / 21.8 / 31.2 / 5.4 ms**; 300-packet load **20.2 / 30.7 / 41.8 / 2.3 ms**. One-way delay needs synchronised clocks or GNS3 captures — **not measured**. |
| QoS marking / priority drops | marked packets and drops from IOS counters | `phase8-qos.md`, `phase8-qos-checks.txt` | R1 Fa0/0 **462** marked EF, 466 sent by priority class, 0 drops; R2 Fa0/0 **465** marked, 0 drops; R3 Fa0/1 **43** marked, 0 drops. Wire check: 12 replies from `2.2.2.2` with DSCP 46. |
| OSPF convergence time | link pause → adjacency down → FULL | GNS3 link capture | **Not measured.** GNS3 is on the Windows host and unreachable from Kali; by user decision Phase 8 was closed with the capture documented as a limitation. |
| Throughput per interface | `ifInOctets` delta ÷ interval | Prometheus/SNMP, Grafana panel | 17 `ifInOctets` and 17 `ifDescr` series collected and graphed; no single summary throughput figure was recorded in the evidence. |
| Platform health (RAM, CPU) | container stats/host memory snapshot | final snapshot + `phase5/6-*.md` | ES **1.26 GiB**, Kibana **579 MiB**, Wazuh indexer **1.306 GiB**, manager **424 MiB**, Grafana **339 MiB**, Prometheus **83 MiB**; CPU <1% per container. Host ~7.1 GiB used / 11 GiB. Both JVM heaps capped at **1024 MiB**. |
| Ingestion rate | events ÷ interval | Elasticsearch `_count` snapshots | Snapshot counts only (above); a continuous events/s figure was not recorded. |
| Alerting delivery | alert docs + action log lines | `phase9-alerting-demo.md`, Kibana logs | **2** Kibana alert documents, `LAB ALERT:` lines present; 2 rules enabled. No SMTP/webhook destination exists (P30). |

## 4. Verified facts vs assumptions

| Verified fact | Source | Assumption / not claimed |
|---|---|---|
| OSPF 6/6 FULL before and after QoS and load test | router CLI, `phase8-qos.md` | OSPF convergence time was not measured. |
| DSCP 46 observed on ICMP replies from `2.2.2.2` | tshark on Kali `eth0` | R1↔R2 / R1↔R3 link marking was not captured; GNS3 capture absent. |
| Suricata sees only Kali-sourced, Kali-destined and broadcast traffic | `step2-visibility-findings.md` | No claim that Suricata monitors victim↔router or router↔router traffic. |
| 7/7 lab scenarios detected | `phase7-attacks.md` | No claim of detection for traffic outside the lab or for passive unseen links. |
| Alerts stored locally and written to Kibana log | `phase9-alerting-demo.md` | Email/webhook delivery is **not** claimed (P30). |
| Victim is policy-contained | brief corrections, `phase7-attacks.md` | The victim is **not** internet-contained because Adapter 1 remains NAT. |
| ES health yellow | `phase5-elk.md` | Expected single-node replica state, not an error. |
| TCP probes `probe_success = 1` | `phase6-monitoring.md` | Probes are unauthenticated reachability checks, not full service health. |
| R1 management uses `192.168.29.20` | P28 | Cause of loopback SSH/SNMP timeout is unconfirmed. |

## 5. Limitations to carry into the report

1. **GNS3 packet capture not performed** — router-to-router DSCP and OSPF
   convergence timing are unverified at packet level; Phase 8 was closed by
   user decision on IOS counters and a Kali-side DSCP capture.
2. **Suricata visibility** — promiscuous mode is enabled, but VMnet8 is a
   learning switch; only Kali-related and broadcast traffic reaches the NIC.
3. **Containment deviation** — FLARE-VM Adapter 1 stays VirtualBox NAT, so the
   victim is not internet-contained; isolation is by policy only.
4. **Local alerting only** — no SMTP host or webhook was configured; a
   `.server-log` connector provides verifiable local notification.
5. **Unmeasured KPIs** — false-positive count, one-way delay, OSPF convergence
   time, continuous ingestion rate and a single throughput number.
6. **Secret hygiene** — the Phase 7 capture was sanitised (P29) and all
   tracked files pass the secret scan; future captures must exclude SNMP.

## 6. Evidence index

| Topic | File |
|---|---|
| Visibility experiment + baseline capture | `docs/evidence/step2-visibility-findings.md`, `eth0-baseline-45s.pcapng`, `eth0-promisc-own-traffic-12s.pcapng` |
| IOS services, keys, loopbacks | `docs/evidence/R{1,2,3}-*.log`, `phase2-verification.md` |
| Wazuh + agents | `phase3-wazuh.md`, `phase3-wazuh-checks.txt`, `phase3-wazuh-windows.txt` |
| Suricata | `phase4-suricata.md`, `phase4-suricata-checks.txt` |
| ELK | `phase5-elk.md`, `phase5-elk-checks.txt` |
| Monitoring | `phase6-monitoring.md`, `phase6-monitoring-checks.txt` |
| Attacks | `phase7-attacks.md`, `phase7-attacks-checks.txt`, `phase7-lab-scan.pcapng` (sanitised) |
| QoS | `phase8-qos.md`, `phase8-qos-checks.txt` |
| Alerting + demo | `phase9-alerting-demo.md`, `demo-20261126T215811Z.log` |
| Problems and fixes P1–P31 | `docs/problems.md` |
| Step-by-step commands | `docs/runbook.md` §§1–14 |
| Diagrams and repo map | `docs/architecture.md` |

## 7. Reproduction (fast path)

```bash
cd ~/hids-nids-lab
./scripts/check-lab.sh                 # all phases green
./scripts/alerting-init.sh             # idempotent connector + 2 rules
./scripts/demo.sh                      # ~10 min, lab-only, logs to docs/evidence/
# verify in Kibana: /api/alerting/rules/_find and .internal.alerts-stack-*
# verify in Grafana: http://127.0.0.1:3000/d/enit-lab-overview
```

Secrets are only in the git-ignored `.env` and rendered git-ignored configs
(mode 600). Do not commit captures containing SNMP; sanitise with
`tshark -r in.pcapng -Y 'not snmp' -w out.pcapng` first (P29).
