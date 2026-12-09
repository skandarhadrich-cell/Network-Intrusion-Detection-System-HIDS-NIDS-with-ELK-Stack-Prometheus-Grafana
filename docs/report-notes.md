# Report-ready notes (course deliverable)

These notes follow the report structure requested in `docs/brief.md`. They
point to verified evidence rather than restating raw output; all numbers used
here come from `docs/final-report.md`. Write in the past tense, date the work
2026-11-24 → 2026-11-28, and include the caveats in §7.

## 1. Introduction

- Context: ENIT 3rd year, Gestion de Réseaux et de Services & Cloud Monitoring,
  Theme 1. Deliverables = technical report + live demo.
- Problem: detect host and network intrusion in a small virtual lab and expose
  measurable detection/network/platform KPIs on dashboards.
- Approach: build a policy-contained lab around three Dynamips Cisco routers,
  deploy Suricata (NIDS), Wazuh (HIDS), an ELK log pipeline and
  Prometheus/Grafana, then run lab-only attack simulations and measure results.
- Result in one sentence: 21/21 lab scenarios detected across NIDS and HIDS
  (7 Phase 7 + 14 Phase 11), alerts indexed in Elasticsearch and confirmed by
  local Kibana alerting, with all platform health checks green.
- Link the reader to `docs/architecture.md` for the two diagrams.

## 2. Project presentation

- Environment: Windows 10 host, VMware Workstation (VMnet8 NAT), VirtualBox
  (host-only adapter), GNS3 2.2.61 with Dynamips 0.2.17 (no GNS3 VM), Kali VM
  (~12 GB RAM) and the reused FLARE-VM (~3 GB RAM).
- IP plan: `docs/ip-plan.md`. Kali `192.168.29.129/24` gw `.2`; R1
  `192.168.29.20` / `192.168.56.2`; victim `192.168.56.21/24` with no gw/DNS;
  transit `10.0.0.0/30`, `10.0.0.4/30`, `10.0.0.8/30`; loopbacks
  `1.1.1.1`/`2.2.2.2`/`3.3.3.3`.
- Tool choices were fixed by the brief; do not re-debate them. Note that
  Logstash was deliberately omitted (Filebeat writes directly to ES) and that
  alerting uses a local `.server-log` connector because no SMTP/webhook
  destination exists.
- Topology diagram: `docs/architecture.md` §1. Telemetry diagram: §2.

## 3. Cahier des charges

### Functional
- Router IOS services: OSPF area 0, SSH (ACL 20), SNMPv2c RO (ACL 30), NTP,
  syslog to Kali, DHCP pool `.60–.79`, ACL 120 infrastructure protection.
- NIDS: Suricata EVE JSON, ET Open + 10 local SIDs (900001–900007,
  900009–900011; 900008 retired as redundant).
- HIDS: Wazuh manager + agents 001 (Kali) and 003 (FLARE-VM), Sysmon, FIM,
  local rules 100100–100106.
- Pipeline: Filebeat → `suricata-*` / `wazuh-elk-*`; Kibana data views.
- Monitoring: 13 Prometheus targets, 7-panel Grafana overview.
- Attack scenarios: 21 lab-only scenarios (7 in Phase 7 + 14 in Phase 11):
  recon, SYN/XMAS/NULL/FIN/ACK/UDP/service scans, SMB/SNMP probes, SSH brute
  force, failed logons, FIM, account discovery, scheduled task, Run-key
  persistence and encoded PowerShell.
- QoS: multi-class DSCP marking, LLQ/CBWFQ/WRED, 80 Mbit/s hierarchical
  shaping on two dedicated QoS links (SW12/SW23, PVST+); rollback scripts.
- Alerting + demo: 2 Kibana rules; reproducible 10-minute script.

### Non-functional
- Heap caps 1024 MiB on Elasticsearch and Wazuh indexer; actual values logged.
- Ports bound to `192.168.29.129` and `127.0.0.1`, never `0.0.0.0`.
- No secrets in the repository; secret scan over all `.env` values passes.
- Lab-only targeting with a hard safety gate in `scripts/demo.sh`.
- Reproducible commands in `docs/runbook.md`; raw output in `docs/evidence/`.

## 4. Realization — environment and methodology

- Work was phased 1–10 with an explicit stop for confirmation after each phase
  (brief §6), then extended with Phase 11 (professor feedback: second QoS
  links, PVST+ redundancy, 14 extra attacks). Phase order and status:
  `README.md`.
- Describe the build sequence briefly: network services → victim segment →
  Wazuh → Suricata → ELK → monitoring → attacks → QoS → alerting → docs.
- Mention the discovery that VMnet8 is a learning switch (P-less evidence in
  `step2-visibility-findings.md`): promiscuous mode is accepted but unicast
  between other hosts never reaches Kali. This shaped the whole evidence
  strategy: NIDS results from Kali-originated traffic, router-to-router
  evidence from GNS3 link captures.
- Mention the problems log `docs/problems.md` P1–P31 as the troubleshooting
  annex; highlight P17 (Wazuh UDP/514 stole router syslog), P21 (Kibana
  encryption key), P29 (secret in pcap) as the three most instructive.

## 5. Tests and results

- Use the KPI table in `docs/final-report.md` §3 as the main results table.
- Include a short narrative for each of the three result families:
  1. **Detection** — 21/21 lab scenarios; Phase 7 SID counts 5→7, 1→2, 1→2;
     Phase 11 SIDs 900004–900011 and Wazuh 100103–100106 each fired at least
     once; brute-force correlation delay 20.3 s from first failure, 4.9 s
     from last.
  2. **Network/QoS** — OSPF 10/10 adjacency entries FULL across five links;
     rev 2 per-class counters (106/200/200/2134/200) and 200/0 policer;
     0 priority drops; 0% ping loss in normal operation; 6.36 s traffic
     outage during a both-ends QoS-link cut; DSCP 46 seen on replies from
     `2.2.2.2` (rev 1 wire check).
  3. **Platform** — 13/13 targets; two heaps at 1024 MiB; ES yellow expected;
     final container memory/CPU snapshot; Kibana alert docs + `LAB ALERT:`
     log lines; Grafana 7 panels.
- Screenshots to take while presenting (from live stack, not invented):
  Wazuh dashboard agents + rule 100102 alert, Kibana `suricata-*` SID search,
  Grafana overview, router `show policy-map interface` counters, Kibana
  alerting rules list, demo log tail.
- Reproduce live with `./scripts/demo.sh`; it writes
  `docs/evidence/demo-<UTC>.log`.

## 6. Conclusion

- What was achieved: an integrated, reproducible, lab-only HIDS/NIDS and
  monitoring platform with verified detection, indexing, alerting and QoS.
- What the lab demonstrates: endpoint-visible NIDS detection, host FIM/logon
  correlation, SIEM-style aggregation and KPI dashboards.
- What it does **not** demonstrate: passive tapped NIDS visibility between
  other hosts, measured OSPF convergence, external email/webhook delivery, or
  internet containment of the victim.
- Possible future work (not done): GNS3 link captures for router-to-router
  DSCP and OSPF timing; offline Suricata replay of those captures; an `.email`
  connector if an SMTP host is provided; extend FIM coverage.

## 7. Mandatory caveats (copy into the report)

1. Containment is **policy-based only**. The reused FLARE-VM keeps VirtualBox
   NAT Adapter 1 (`10.0.2.15`, gw `10.0.2.2`), so the victim is **not
   internet-contained**. Adapter 2 is `192.168.56.21/24` with blank gateway
   and DNS. Never target `.56.1`, `.1`, `.2`, `.254` or `.56.100`.
2. Suricata runs in promiscuous mode, but on VMnet8 it sees only traffic
   sourced from Kali, destined to Kali, or broadcast. Router-to-router
   OSPF/QoS evidence must come from GNS3 link captures, not Suricata.
3. The GNS3 R1↔R2 capture was not performed; Phase 8 was closed on IOS
   counters plus a Kali-side DSCP capture by user decision. State this as a
   documented limitation.
4. Alerting is local (`.server-log` + alert documents). No email or webhook
   delivery is claimed.
5. Elasticsearch health `yellow` is expected for a single-node cluster.
6. `access-list 121` was proposed but never applied; it is not part of the
   verified configuration.
7. SNMPv2c uses a lab-only community string that travels in cleartext; the
   committed Phase 7 capture was sanitised to remove SNMP (P29).

## 8. Bibliography / annexes

- Tool documentation: Wazuh 4.13, Suricata 8.0, Elasticsearch/Kibana/Filebeat
  8.19, Prometheus 3.16, Grafana 13.2, Cisco IOS 15.3 QoS configuration guides.
- Annex A: `docs/ip-plan.md`; Annex B: `docs/runbook.md`; Annex C:
  `docs/evidence/` (raw outputs and captures); Annex D: `docs/problems.md`;
  Annex E: `docs/architecture.md`; Annex F: `docs/final-report.md`.
- Do not paste `.env` contents, certificates, real configs or unsanitised
  captures into the report.
