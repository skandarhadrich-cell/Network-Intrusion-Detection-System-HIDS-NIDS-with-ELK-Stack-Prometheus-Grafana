<div align="center">

# 🛡️ HIDS/NIDS Monitoring Platform

### ENIT — GRS & Cloud Monitoring · Theme 1

A lab-only **network + host intrusion detection** platform built on a three-router
Cisco OSPF fabric, with **Suricata**, **Wazuh**, an **Elasticsearch/Kibana**
pipeline, and **Prometheus/Grafana** monitoring.

<p>
  <img alt="Wazuh" src="https://img.shields.io/badge/Wazuh-4.13.0-3C8CBE?style=flat-square">
  <img alt="Suricata" src="https://img.shields.io/badge/Suricata-8.0.8-EA4C4C?style=flat-square">
  <img alt="Elastic" src="https://img.shields.io/badge/Elastic-8.19.0-005571?style=flat-square&logo=elastic&logoColor=white">
  <img alt="Prometheus" src="https://img.shields.io/badge/Prometheus-3.16.0-E6522C?style=flat-square&logo=prometheus&logoColor=white">
  <img alt="Grafana" src="https://img.shields.io/badge/Grafana-13.2.7-F46800?style=flat-square&logo=grafana&logoColor=white">
  <img alt="GNS3" src="https://img.shields.io/badge/GNS3-2.2.61-1E90FF?style=flat-square">
  <img alt="Cisco IOS" src="https://img.shields.io/badge/Cisco_IOS-15.3-1BA0D7?style=flat-square&logo=cisco&logoColor=white">
  <img alt="Status" src="https://img.shields.io/badge/status-verified-2EA043?style=flat-square">
</p>

**21/21 attack scenarios detected · 10/10 OSPF adjacencies FULL · 6.36 s QoS failover · 13/13 monitoring targets**

</div>

---

## 📖 Contents

- [Project brief & scope](#-project-brief--scope)
- [Architecture](#-architecture)
- [Quality of Service](#-quality-of-service)
- [Detection engineering](#-detection-engineering)
- [Platform & telemetry](#-platform--telemetry)
- [Results & KPIs](#-results--kpis)
- [Quick start](#-quick-start)
- [Repository map](#-repository-map)
- [Evidence index](#-evidence-index)
- [Troubleshooting](#-troubleshooting)
- [Limitations & responsible use](#-limitations--responsible-use)

---

## 🎯 Project brief & scope

The goal was to build a reproducible **HIDS/NIDS and monitoring lab** that detects
real attack behaviour, ships every alert into a SIEM-style pipeline, and exposes
network health through dashboards — without touching the real LAN or the internet.

| Requirement | Implementation |
|---|---|
| NIDS | Suricata 8.0.8 on Kali `eth0`, ET Open + 10 local SIDs |
| HIDS | Wazuh 4.13.0 manager, agents on Kali and the Windows victim |
| Log pipeline | Filebeat → Elasticsearch 8.19.0 → Kibana, **no Logstash** |
| Monitoring | Prometheus 3.16.0 + Grafana 13.2.7 + node/SNMP/blackbox exporters |
| Network | R1/R2/R3 OSPF area 0, five links, no default route, no NAT |
| QoS | Multi-class DSCP marking, LLQ/CBWFQ/WRED, shaped dedicated links |
| Attacks | 21 lab-only scenarios, all detected |
| Alerting | 2 Kibana rules + local `.server-log` connector |

### Rules of engagement

| Allowed targets | Never targeted |
|---|---|
| R1 `192.168.29.20` | Host adapter `192.168.29.1` |
| R1 `192.168.56.2` | NAT gateway / DNS `192.168.29.2` |
| Victim `192.168.56.21` | VMware DHCP `192.168.29.254` |
| `10.0.0.0/24` transit (read-only checks) | VirtualBox host `192.168.56.1` |
| Kali local test folder | VirtualBox DHCP `192.168.56.100` |
| — | Real LAN, internet, or any other address |

Every attack script enforces this allow-list in a hard `case` gate before running.

> **Containment is policy-based, not topological.** FLARE-VM keeps its
> VirtualBox NAT adapter (`10.0.2.15`, gateway `10.0.2.2`) as required by the
> brief, so the victim itself is **not internet-contained**. Isolation comes from
> the target allow-list, the absence of a router default route, the absence of
> NAT/masquerade for lab traffic, and the victim's lab adapter having no gateway.

---

## 🏗️ Architecture

<p align="center">
  <img src="assets/gns3-architecture.png" alt="GNS3 topology: R1, R2, R3, SW12, SW23 and two Cloud nodes" width="720">
</p>

<p align="center"><i>Actual GNS3 project: three routers, two c3725 + NM-16ESW switches, and the two Cloud links to VMware NAT and VirtualBox Host-Only.</i></p>

```mermaid
flowchart TB
  subgraph HOST["Windows host"]
    FLARE["FLARE-VM (victim)<br/>Adapter 1: VirtualBox NAT 10.0.2.15/24, gw 10.0.2.2<br/>Adapter 2: 192.168.56.21/24, no gw/DNS"]
    GNS3["GNS3 2.2.61 + Dynamips 0.2.17<br/>Cisco IOS routers"]
  end

  subgraph LAB["GNS3 OSPF area 0 — no default route, no NAT"]
    R1["R1<br/>Fa1/0 192.168.29.20<br/>Fa2/0 192.168.56.2<br/>Fa3/0 10.0.0.13<br/>Lo0 1.1.1.1"]
    R2["R2<br/>Fa0/0 10.0.0.2<br/>Fa0/1 10.0.0.5<br/>Fa1/0 10.0.0.14<br/>Fa2/0 10.0.0.17<br/>Lo0 2.2.2.2"]
    R3["R3<br/>Fa0/0 10.0.0.6<br/>Fa0/1 10.0.0.9<br/>Fa1/0 10.0.0.18<br/>Lo0 3.3.3.3"]
    SW12["SW12<br/>c3725 + NM-16ESW<br/>PVST+ (802.1D)"]
    SW23["SW23<br/>c3725 + NM-16ESW<br/>PVST+ (802.1D)"]
  end

  KALI["Kali<br/>eth0 192.168.29.129/24<br/>default gw 192.168.29.2<br/>lab routes via R1 192.168.29.20"]

  HOSTNW["VMware NAT net 192.168.29.0/24<br/>host adapter .1 / DHCP .254 — never targets"]
  VMNET["VirtualBox Host-Only 192.168.56.0/24<br/>host .1 / DHCP .100 — never targets"]

  FLARE --- VMNET
  VMNET ---|"Fa2/0 .2"| R1
  KALI --- HOSTNW
  HOSTNW ---|"Fa1/0 .20"| R1
  R1 ---|"legacy 10.0.0.0/30 Fa0/0 cost 100"| R2
  R2 ---|"legacy 10.0.0.4/30 Fa0/1 cost 100"| R3
  R3 ---|"legacy 10.0.0.8/30 Fa0/1 cost 100"| R1
  R1 ---|"QoS 10.0.0.12/30 Fa3/0 cost 1"| SW12
  SW12 ---|"Fa1/1"| R2
  R2 ---|"QoS 10.0.0.16/30 Fa2/0 cost 1"| SW23
  SW23 ---|"Fa1/1"| R3
  SW12 ===|"2 inter-switch links (STP loop)"| SW23
  GNS3 -. hosts .-> LAB
```

### Addressing

**VMnet8 NAT — `192.168.29.0/24`**

| Host | Address | Note |
|---|---|---|
| Windows host adapter | `192.168.29.1` | never a target |
| NAT gateway + DNS | `192.168.29.2` | never a target |
| R1 `Fa1/0` | `192.168.29.20` | static, outside the DHCP pool |
| Kali `eth0` | `192.168.29.129` | DHCP lease |
| VMware DHCP | `.254`, pool `.128–.253` | never used for statics |

**Victim segment — `192.168.56.0/24` (VirtualBox Host-Only)**

| Host | Address | Note |
|---|---|---|
| R1 `Fa2/0` | `192.168.56.2` | gateway for the lab segment |
| FLARE-VM Adapter 2 | `192.168.56.21` | static, no gateway, no DNS |
| FLARE-VM Adapter 1 | `10.0.2.15` | VirtualBox NAT, preserved as-is |
| VirtualBox host / DHCP | `.1` / `.100` | never targets |

**Router interlinks**

| Link | Subnet | Endpoints | OSPF cost |
|---|---|---|---|
| Legacy R1–R2 | `10.0.0.0/30` | R1 `.1`, R2 `.2` | 100 |
| Legacy R2–R3 | `10.0.0.4/30` | R2 `.5`, R3 `.6` | 100 |
| Legacy R3–R1 | `10.0.0.8/30` | R3 `.9`, R1 `.10` | 100 |
| **QoS R1–R2** via SW12 | `10.0.0.12/30` | R1 `Fa3/0 .13`, R2 `Fa1/0 .14` | 1 |
| **QoS R2–R3** via SW23 | `10.0.0.16/30` | R2 `Fa2/0 .17`, R3 `Fa1/0 .18` | 1 |

R1 also has `Fa0/0 10.0.0.1/30` and `Fa0/1 10.0.0.10/30`; loopbacks are
`1.1.1.1`, `2.2.2.2`, `3.3.3.3`.

### Routing and containment rules

1. **No router has a default route.** R1 owns `192.168.29.0/24` as connected;
   R2/R3 learn everything through OSPF.
2. **No NAT or masquerade** for `192.168.29.0/24` or `10.0.0.0/24`. Kali
   `ip_forward=1` is inherited from the distro and forwards nothing by itself.
3. The victim's lab adapter has **no gateway and no DNS**; it reaches the lab
   only through R1 `192.168.56.2`.
4. **Nothing is bridged to the physical LAN**; GNS3 Cloud nodes bind only to
   virtual adapters.
5. ACL 20 restricts SSH, ACL 30 restricts SNMP to Kali, ACL 120 blocks
   infrastructure addresses. The proposed ACL 121 was **never applied**.

<details>
<summary><b>Verified router state (2026-12-09)</b></summary>

- OSPF area 0: **10/10 adjacency entries FULL** across five links
  (R1 3 neighbours, R2 4, R3 3).
- SSHv2 only, SNMPv2c read-only from `192.168.29.129`, NTP from Kali,
  syslog to `/var/log/lab/routers.log`.
- DHCP pool `.60–.79`; no router serves a default route.
- Pre-change snapshots: `evidence/before/`; sanitised live configs:
  `scripts/ios/R{1,2,3}.cfg`.

</details>

---

## 🚦 Quality of Service

The professor's feedback asked for a **second link between R1–R2 and R2–R3
responsible for QoS**, with layer-2 redundancy. Two dedicated links were added
through emulated switches, and the legacy triangle was kept as failover.

### Dedicated QoS links

| Link | Subnet | Path | OSPF |
|---|---|---|---|
| R1 `Fa3/0` ↔ R2 `Fa1/0` | `10.0.0.12/30` | R1 → SW12 `Fa1/0` … `Fa1/1` → R2 | cost 1 |
| R2 `Fa2/0` ↔ R3 `Fa1/0` | `10.0.0.16/30` | R2 → SW23 `Fa1/0` … `Fa1/1` → R3 | cost 1 |

SW12 and SW23 are also joined by **two parallel inter-switch links**
(`Fa1/2` and `Fa1/3`) to create a deliberate L2 loop that spanning tree must
break. CDP confirmed all four router-facing ports and both inter-switch links.

### Multi-class policy

| Class | Classification ACL | Mark | Egress treatment |
|---|---|---|---|
| Voice | ICMP | EF (46) | `priority percent 10` (LLQ) |
| Video | TCP 80, 443 | AF41 (34) | `bandwidth percent 20` |
| Signaling | UDP/TCP 53 | CS3 (24) | `bandwidth percent 5` |
| Critical | TCP 22, 3389 | AF21 (18) | `bandwidth percent 15` + WRED |
| Bulk | TCP 20, 21, 5001 | AF11 (10) | `bandwidth percent 10` + WRED; policed at 5 Mbit/s |
| Default | everything else | — | `fair-queue` |

- **Edge marking** `PM-LAB-MARK-IN` is applied on R1 `Fa1/0` and `Fa2/0`.
- **Legacy links** carry `PM-LAB-QUEUE-OUT` on both ends.
- **QoS links** carry `PM-LAB-SHAPE-OUT`: `shape average 80000000` with
  `PM-LAB-QUEUE-OUT` as the child policy.
- Bulk traffic above 5 Mbit/s is marked AF11 when conforming and dropped when
  exceeding, so it cannot starve the real-time classes.

### Verified counters

R1 `Fa3/0` after one burst per class:

| Class | DSCP | Packets |
|---|---|---:|
| Voice | EF | 106 |
| Video | AF41 | 200 |
| Signaling | CS3 | 200 |
| Critical | AF21 | 2134 *(includes the SSH session)* |
| Bulk | AF11 | 200 *(policer: 200 conformed / 0 exceeded)* |

Priority-class drops: **0**. Shaping: `cir 80000000, bc 320000, be 320000`.

### Failover test

Both ends of the R1–R2 QoS link were shut in parallel to simulate a cable cut:

| Test | Result |
|---|---|
| 150 pings at 0.2 s during a ~10 s cut | **120/150 received (20% loss)** |
| Longest gap | **6.36 s** |
| Recovery | traffic resumed over the legacy triangle, then 0% loss |
| OSPF after recovery | back to FULL, shaping still attached |

A one-sided shutdown produced 43.75% loss — expected OSPF asymmetry, because the
far end keeps the adjacency until its 40 s dead timer. That is why the documented
test shuts both ends.

### ⚠️ Spanning tree: PVST+, not RSTP

The Dynamips `NM-16ESW` module implements **802.1D PVST+ only** and has **no
`spanning-tree mode` command**, so RSTP/Rapid-PVST cannot be enabled on this
emulated switch. PVST+ root/blocked-port behaviour protects the loop today; on
real Catalyst hardware the equivalent is:

```
spanning-tree mode rapid-pvst
```

True RSTP would require Cisco IOU L2 (GNS3 VM) or another L2 platform. The
switch consoles are on the Windows host and are not reachable from Kali, so the
root/blocked-port output still needs to be captured manually:

```
show interfaces status
show spanning-tree vlan 1
show spanning-tree root
show cdp neighbors
```

Files: `scripts/ios/qos-R{1,2,3}.cmd`,
`scripts/ios/qos-rollback-R{1,2,3}.cmd`.

---

## 🔎 Detection engineering

### Suricata — local NIDS rules

| SID | Scenario | Technique |
|---|---|---|
| 900001 | TCP SYN sweep (20 SYNs / 10 s) | T1046 / T1595 |
| 900002 | XMAS scan (`FPU`) | T1595 |
| 900003 | ICMP echo sweep (10 / 10 s) | T1595 |
| 900004 | UDP port scan (25 probes / 10 s) | T1046 |
| 900005 | TCP NULL scan (no flags) | T1595 |
| 900006 | TCP FIN scan | T1595 |
| 900007 | TCP ACK scan (`dsize:0`, `window:1024`) | T1595 |
| 900009 | SMB enumeration / share listing | T1135 |
| 900010 | SNMP default-community probe | T1046 |
| 900011 | SSH connection burst (brute force) | T1110 |

SID 900008 was retired as redundant with 900001. The full ET Open feed adds
53,603 rules; Suricata loads **53,607 rules with 0 failures**.

Scan rules use `flow:stateless` plus `threshold:type both` so one scan burst
produces exactly one alert. The ACK rule additionally requires an empty payload
and the Nmap window size, which removed all ambient ACK/data false positives.

### Wazuh — local HIDS rules

| Rule | Level | Detection |
|---|---|---|
| 100100 | 8 | Discovery binaries (`whoami`, `systeminfo`, `nltest`, `quser`) |
| 100101 | 10 | FIM change/add under `labtest` |
| 100102 | 12 | 5 × Windows 4625 in 120 s (T1110) |
| 100103 | 10 | Scheduled task created (Security 4698 → base 60228) |
| 100104 | 8 | Registry Run-key persistence (Sysmon 13 → base 92300) |
| 100105 | 10 | Encoded PowerShell (Sysmon 1, `-enc`) |
| 100106 | 6 | Local account discovery (`net.exe` / `net1.exe`) |

Sysmon supplies process-creation and registry telemetry; Windows Security
auditing supplies logon failures and scheduled-task events. **Other Object
Access Events** must be enabled on the victim for event 4698.

### Attack campaign — 21/21 detected

<details open>
<summary><b>Phase 7 — baseline scenarios (7/7)</b></summary>

| # | Scenario | Tool | Target | Alert |
|---|---|---|---|---|
| 1 | ICMP sweep | `ping -c 12 -i 0.2` | R1 `.20` | 900003 |
| 2 | TCP SYN scan | `nmap -sS -F` | victim `.21` | 900001 |
| 3 | XMAS scan | `nmap -sX -F` | victim `.21` | 900002 |
| 4 | TCP SYN scan | `nmap -sS -F` | R1 `.56.2` | 900001 |
| 5 | Failed logons | `nxc winrm` ×5 as `labghost` | victim `.21` | 100102 (+60122) |
| 6 | FIM + discovery | PowerShell file writes, `whoami`, `systeminfo` | victim `.21` | 100101, 100100 |
| 7 | Linux FIM | file create + append | Kali agent 001 | 100101 |

</details>

<details open>
<summary><b>Phase 11 — additional scenarios (14/14)</b></summary>

| # | Scenario | Tool | Target | Alert |
|---|---|---|---|---|
| 8 | ICMP sweep | `ping -c 12 -i 0.2` | victim `.21` | 900003 |
| 9 | XMAS scan | `nmap -sX -F` | victim `.21` | 900002 |
| 10 | NULL scan | `nmap -sN -F` | victim `.21` | 900005 |
| 11 | FIN scan | `nmap -sF -F` | victim `.21` | 900006 |
| 12 | ACK scan | `nmap -sA -F` | victim `.21` | 900007 |
| 13 | UDP scan | `nmap -sU` (25 ports) | victim `.21` | 900004 |
| 14 | Service/version scan | `nmap -sV -F` | victim `.21` | 900001 |
| 15 | SMB enumeration | `smbclient -L //.21 -N` | victim `.21` | 900009 |
| 16 | SNMP default community | `snmpwalk -v2c -c public` | R1 `.20` | 900010 |
| 17 | SSH auth burst | `nmap ssh-brute` (13 guesses) | R1 `.20` | 900011 |
| 18 | Local account discovery | `net user`, `net localgroup administrators` | victim `.21` | 100106 ×2 |
| 19 | Scheduled-task creation | `schtasks /create` | victim `.21` | 100103 |
| 20 | Run-key persistence | `reg add …\CurrentVersion\Run` | victim `.21` | 100104 |
| 21 | Encoded PowerShell | `powershell -EncodedCommand` | victim `.21` | 100105 |

</details>

Evidence window: **`2026-12-09T15:57:25Z → 15:58:38Z`** — 12 NIDS alerts for
10 network scenarios and 5 HIDS alerts for 4 host scenarios (child processes
produce the extra alerts). Reproduce with `scripts/attacks-phase11.sh`.

**Mean time to detect (brute force):** first 4625 at `21:31:03.274` → rule
100102 at `21:31:23.619` = **20.3 s** from the first failure, **4.9 s** from the
last. The 5-in-120 s correlation window explains the delay. Other scenarios were
not time-instrumented, so no MTTD is claimed for them.

---

## 🧩 Platform & telemetry

Three independent compose projects keep the stacks isolated and restartable:

| Project | Services | Published ports |
|---|---|---|
| `hids-nids-lab` (Wazuh) | manager, indexer, dashboard | `443`, `9200`, `55000` |
| `hids-nids-elk` | Elasticsearch, Kibana, Filebeat | `9201`, `5602` |
| `hids-nids-monitoring` | Prometheus, Grafana, node/SNMP/blackbox exporters | `9090`, `3000` |

Every port is bound to `192.168.29.129` **and** `127.0.0.1` — never `0.0.0.0`.

```mermaid
flowchart LR
  subgraph SOURCES["Sources"]
    SUR["Suricata 8.0.8<br/>eth0 promiscuous"]
    EVE["/var/log/suricata/eve.json"]
    WAZ["Wazuh manager 4.13.0<br/>agents 001 Lali, 003 FLARE-VM"]
    ALERTS["/var/ossec/logs/alerts/alerts.json"]
    RTR["R1/R2/R3<br/>syslog + SNMP"]
  end

  subgraph ELK["hids-nids-elk"]
    FB["Filebeat 8.19.0<br/>2 filestream inputs, no Logstash"]
    ES["Elasticsearch 8.19.0<br/>:9201, 1 GiB heap"]
    KB["Kibana 8.19.0<br/>:5602"]
    ALERT["2 .es-query rules<br/>+ .server-log connector"]
  end

  subgraph WAZSTACK["hids-nids-lab"]
    IDX["Wazuh indexer<br/>:9200, 1 GiB heap"]
    DASH["Wazuh dashboard<br/>:443"]
  end

  subgraph MON["hids-nids-monitoring"]
    PROM["Prometheus 3.16.0 :9090"]
    GRAF["Grafana 13.2.7 :3000<br/>7-panel overview"]
    EXP["node / SNMP / blackbox<br/>exporters"]
  end

  SUR --> EVE --> FB
  WAZ --> ALERTS --> FB
  WAZ --> IDX --> DASH
  FB -->|"suricata-* / wazuh-elk-*"| ES
  ES --> KB
  KB --> ALERT
  RTR -->|"UDP 514 rsyslog"| WAZ
  RTR -->|"SNMPv2c ACL 30"| EXP
  EXP --> PROM --> GRAF
  ES -. "health via blackbox TCP probe" .-> EXP
```

- **Heap caps:** Elasticsearch and the Wazuh indexer both run at
  `-Xms1024m -Xmx1024m` (1 GiB).
- **Footprint:** ES ≈ 1.26 GiB, Wazuh indexer ≈ 1.31 GiB, Kibana ≈ 579 MiB,
  manager ≈ 424 MiB, Grafana ≈ 339 MiB, Prometheus ≈ 83 MiB.
- **Monitoring:** 13 scrape targets (router SNMP, loopbacks, Wazuh API, Kibana,
  Suricata health via TCP probes, local node metrics) and a 7-panel Grafana
  dashboard (`enit-lab-overview`).
- **Alerting:** two Kibana `.es-query` rules (Wazuh 100102; Suricata custom
  SIDs) with `notify_when: onActiveAlert`. With no SMTP/webhook in `.env`,
  notifications go to the Kibana container log and `.internal.alerts-stack-*`.
- **Secrets:** only in the git-ignored `.env` and rendered git-ignored configs
  (`elk/config/filebeat.yml`, `monitoring/config/snmp.yml`), mode 600.

---

## 📊 Results & KPIs

| KPI | Verified result |
|---|---|
| Detection rate | **21/21 = 100%** of lab scenarios produced ≥1 local alert |
| Brute-force MTTD | **20.3 s** from first failure / **4.9 s** from last |
| OSPF | **10/10 adjacency entries FULL** before/after QoS and failover |
| Packet loss | **0%** normal and under load; **20%** during the 6.36 s cut |
| RTT baseline | `16.6 / 27.7 / 40.1 ms` min/avg/max, mdev 4.5 ms |
| QoS marking | Voice 106, Video 200, Signaling 200, Critical 2134, Bulk 200; policer 200/0 |
| Priority drops | **0** |
| Monitoring | **13/13** targets up; Grafana API 200 |
| Alerting | 2 rules enabled; 2 alert documents; `LAB ALERT:` log lines present |
| Platform | both JVM heaps capped at 1024 MiB; CPU < 1% per container |

**Not measured / not claimed:** precision/recall, false-positive rate on benign
traffic, one-way delay, sustained throughput, and OSPF adjacency-down time. The
detection figure means “at least one lab rule fired”, not statistical accuracy.

---

## 🚀 Quick start

### Prerequisites

- Kali Linux with Docker + Compose, Suricata 8.x, Python 3, `nmap`, `smbclient`,
  `snmpwalk`, `nxc` (NetExec)
- GNS3 with the R1/R2/R3 project and the Windows FLARE-VM victim
- Layer-2 reachability from Kali to `192.168.29.20` through the GNS3 Cloud node

### Bring-up

```bash
git clone git@github.com:skandarhadrich-cell/Network-Intrusion-Detection-System-HIDS-NIDS-with-ELK-Stack-Prometheus-Grafana.git
cd Network-Intrusion-Detection-System-HIDS-NIDS-with-ELK-Stack-Prometheus-Grafana

cp .env.example .env && chmod 600 .env
# fill in every password/secret in .env — never commit it

# Wazuh
./scripts/wazuh-init.sh
sudo docker compose up -d
./scripts/wazuh-post-up.sh

# ELK
./scripts/elk-init.sh
sudo docker compose -f docker-compose.elk.yml up -d
./scripts/elk-init.sh        # second pass: sync kibana_system + data views

# Monitoring
./scripts/monitoring-init.sh
sudo docker compose -f docker-compose.monitoring.yml up -d

# NIDS
sudo -v && ./scripts/suricata-deploy.sh
sudo systemctl restart suricata   # reload socket is broken on this build

# Kibana alerting rules
./scripts/alerting-init.sh

# Health check
./scripts/check-lab.sh
```

### Demo and attacks

```bash
./scripts/demo-visual.sh                 # start stacks + open the four UIs
./scripts/demo.sh                        # ~10-minute lab-only run-through
sudo -v && ./scripts/attacks-phase11.sh  # 14 extra scenarios, hard target gate
```

`demo.sh` and `attacks-phase11.sh` write timestamped logs to `evidence/` and
refuse to run against anything outside the documented lab addresses.

---

## 📁 Repository map

```
.
├── README.md                     # this page
├── assets/                       # GNS3 topology screenshot
├── evidence/                     # raw proof: logs, checks, pcaps, sanitised configs
├── docker-compose.yml            # Wazuh manager + indexer + dashboard
├── docker-compose.elk.yml        # Elasticsearch + Kibana + Filebeat
├── docker-compose.monitoring.yml # Prometheus + Grafana + exporters
├── wazuh/                        # manager config, local rules 100100–100106
├── suricata/                     # suricata.yaml + local SIDs 900001–900011
├── elk/                          # Filebeat template and config
├── monitoring/                   # Prometheus, Grafana, exporter configs
├── alerting/                     # Kibana rule definitions
├── scripts/                      # bring-up, health check, IOS CLI, demo, attacks
│   └── ios/                      # router configs, QoS and rollback scripts
└── .env.example                  # template; copy to .env (git-ignored)
```

---

## 🗂️ Evidence index

<details>
<summary><b>Raw outputs and captures (36 files)</b></summary>

| Area | Files |
|---|---|
| Router baseline | `evidence/before/R{1,2,3}-before.{cfg,log}` |
| Router verification | `evidence/after/R{1,2,3}-{save,verify}.log` |
| Router services | `evidence/R{1,2,3}-{keys,loopback,services}.log`, `evidence/R2-lockdown.log` |
| Wazuh | `evidence/phase3-wazuh-checks.txt`, `phase3-wazuh-windows.txt` |
| Suricata | `evidence/phase4-suricata-checks.txt` |
| ELK | `evidence/phase5-elk-checks.txt` |
| Monitoring | `evidence/phase6-monitoring-checks.txt` |
| Attacks (Phase 7) | `evidence/phase7-attacks-checks.txt`, `phase7-lab-scan.pcapng` |
| Attacks (Phase 11) | `evidence/phase11-attacks-20261209T155725Z.log` |
| QoS | `evidence/phase8-qos-checks.txt` |
| Alerting/demo | `evidence/demo-20261126T215811Z.log` |
| Visibility baseline | `evidence/eth0-baseline-45s.pcapng`, `eth0-promisc-own-traffic-12s.pcapng` |

> All narrative documentation now lives in this README. The previous phase
> notes remain available in git history under the `pre-readme-consolidation` tag.

</details>

---

## 🧯 Troubleshooting

<details>
<summary><b>Problems hit during the build, and the fixes that worked</b></summary>

| # | Symptom | Fix |
|---|---|---|
| P1 | `tshark -w` → permission denied under `sudo` | use `sudo -n tshark`, or pre-create the file with the right owner |
| P5 | `docker` unusable after `usermod -aG docker` | log out/in or use `sudo -n docker` for the current session |
| P6 | `crypto key generate rsa` looks unsupported | run it in **config** mode, not exec mode |
| P10 | GNS3 Cloud link is up/up but carries no frames | map the Cloud **port index** to the correct host adapter |
| P11 | Kali lab routes vanish after reboot | NetworkManager dispatcher `90-lab-routes` |
| P13 | Wazuh manager crash-loops on the API user | password must satisfy the indexer policy; re-run `wazuh-init.sh` |
| P17 | Router syslog disappears after Wazuh starts | Wazuh had bound UDP/514; keep 514 owned by host rsyslog |
| P20 | Suricata rejects a local rule | `itype:8`, not `itype:echo-request`, on this build |
| P21 | Kibana will not start | correct `KIBANA_ENCRYPTION_KEY` name and a ≥32-char value |
| P24 | `.env` still had example passwords | init scripts refuse placeholders; regenerate secrets |
| P29 | Saved pcap contained the SNMP community | sanitise captures; never commit cleartext community strings |
| P31 | Wrong victim IP after a rebuild | re-check `WIN_VICTIM_IP`; scripts gate on lab addresses |

**Switch caveat:** `NM-16ESW` has no `spanning-tree mode`; use PVST+ commands
(`spanning-tree vlan 1 root primary|secondary`). RSTP needs a different L2 image.

**Suricata reload:** `systemctl reload suricata` fails because the command socket
is missing; use `systemctl restart suricata`.

</details>

---

## ⚠️ Limitations & responsible use

- **Policy containment, not air-gap.** The victim keeps VirtualBox NAT, so the
  lab must not be presented as internet-isolated. No lab traffic is NATed and no
  router has a default route.
- **NIDS visibility is partial.** Suricata on `eth0` sees only Kali-sourced,
  Kali-destined and broadcast traffic. Router-to-router or victim-to-router
  traffic is not visible without a GNS3 link capture.
- **RSTP is not available** on the emulated `NM-16ESW`; the lab uses PVST+.
  Switch root/blocked-port output still has to be pasted from the GNS3 console.
- **Detection is scenario-based.** 21/21 means one lab rule fired per scenario;
  no precision, recall or false-positive rate is claimed.
- **No external alert delivery.** Kibana writes to its own log; no SMTP or
  webhook destination is configured.
- **Lab use only.** Every script hard-codes the allowed targets. Do not reuse
  the scanning or brute-force steps outside this lab.

---

<div align="center">

**Built for ENIT — GRS & Cloud Monitoring (Theme 1)**

*Wazuh · Suricata · Elastic · Prometheus · Grafana · GNS3 · Cisco IOS*

</div>
