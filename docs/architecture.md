# Final architecture (verified 2026-12-09)

## 1. Network topology

```mermaid
flowchart TB
  subgraph HOST["Windows host"]
    FLARE["FLARE-VM (victim)<br/>Adapter 1: VirtualBox NAT 10.0.2.15/24, gw 10.0.2.2<br/>Adapter 2: 192.168.56.21/24, no gw/DNS"]
    GNS3["GNS3 2.2.61 + Dynamips 0.2.17<br/>Cisco 7200 / IOS 15.3(3)XB12"]
  end

  subgraph LAB["GNS3 OSPF area 0 — no default route, no NAT"]
    R1["R1<br/>Fa1/0 192.168.29.20<br/>Fa2/0 192.168.56.2<br/>Fa3/0 10.0.0.13<br/>Lo0 1.1.1.1"]
    R2["R2<br/>Fa0/0 10.0.0.2<br/>Fa0/1 10.0.0.5<br/>Fa1/0 10.0.0.14<br/>Fa2/0 10.0.0.17<br/>Lo0 2.2.2.2"]
    R3["R3<br/>Fa0/0 10.0.0.6<br/>Fa0/1 10.0.0.9<br/>Fa1/0 10.0.0.18<br/>Lo0 3.3.3.3"]
    SW12["SW12<br/>c3725 + NM-16ESW<br/>PVST+ (802.1D)"]
    SW23["SW23<br/>c3725 + NM-16ESW<br/>PVST+ (802.1D)"]
  end

  KALI["Kali (this machine)<br/>eth0 192.168.29.129/24<br/>default gw 192.168.29.2<br/>lab routes via R1 192.168.29.20"]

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

**Verified state**: OSPF **10/10 adjacency entries FULL** across five links;
router services SSH-only (ACL 20), SNMPv2c readonly from `192.168.29.129` only
(ACL 30), NTP from Kali, syslog to `/var/log/lab/routers.log`, DHCP pool
`.60–.79`, ACL 120 blocks infrastructure addresses. ACL 121 was proposed but
**never applied**. QoS: multi-class DSCP marking at the R1 edge, LLQ/CBWFQ/WRED
on the legacy links, and 80 Mbit/s hierarchical shaping + queueing on the two
dedicated QoS links. The `NM-16ESW` switches run PVST+ (802.1D) because the
Dynamips module has no RSTP/`spanning-tree mode`.

**Containment deviation**: the victim keeps its VirtualBox NAT adapter, so it
is **not internet-contained**. Isolation is by policy (lab-only targets, no
router default route, no NAT/masquerade, lab adapter without gateway), not by
topology.

## 2. Detection and telemetry pipelines

```mermaid
flowchart LR
  subgraph SOURCES["Sources on Kali / lab"]
    SUR["Suricata 8.0.8<br/>eth0 promiscuous, ET Open + 10 local SIDs (900001–900011, 900008 retired)"]
    EVE["/var/log/suricata/eve.json"]
    WAZ["Wazuh manager 4.13.0<br/>agents 001 Lali, 003 FLARE-VM"]
    ALERTS["/var/ossec/logs/alerts/alerts.json"]
    RTR["R1/R2/R3<br/>syslog + SNMP"]
  end

  subgraph ELK["Compose project hids-nids-elk"]
    FB["Filebeat 8.19.0<br/>2 filestream inputs, no Logstash"]
    ES["Elasticsearch 8.19.0<br/>192.168.29.129:9201, 1 GiB heap"]
    KB["Kibana 8.19.0<br/>192.168.29.129:5602"]
    ALERT["2 .es-query rules<br/>+ .server-log connector"]
  end

  subgraph WAZSTACK["Compose project hids-nids-lab"]
    IDX["Wazuh indexer<br/>:9200, 1 GiB heap"]
    DASH["Wazuh dashboard<br/>:443"]
  end

  subgraph MON["Compose project hids-nids-monitoring"]
    PROM["Prometheus 3.16.0 :9090<br/>7d retention"]
    GRAF["Grafana 13.2.7 :3000<br/>7-panel overview"]
    EXP["node / snmp / blackbox exporters<br/>internal only"]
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

**Published ports**: `443`, `9200`, `55000` (Wazuh); `9201`, `5602` (ELK);
`9090`, `3000` (monitoring) — each bound to `192.168.29.129` and
`127.0.0.1` only, never `0.0.0.0`. UDP 514 is owned by host rsyslog and is
**not** published by Wazuh.

**Visibility limit**: Suricata on `eth0` sees only Kali-sourced,
Kali-destined and broadcast traffic, even with promiscuous mode enabled.
OSPF reconvergence and router-to-router QoS evidence require GNS3 link
captures, which were not available from Kali (documented limitation).

## 3. Repository map

| Path | Role |
|---|---|
| `docker-compose.yml` | Wazuh manager + indexer + dashboard |
| `docker-compose.elk.yml` | Elasticsearch, Kibana, Filebeat |
| `docker-compose.monitoring.yml` | Prometheus, Grafana, node/SNMP/blackbox exporters |
| `wazuh/`, `suricata/` | Stack overrides, local rules 100100–100106, SIDs 900001–900011 (900008 retired) |
| `elk/`, `monitoring/`, `alerting/` | Filebeat template, exporter configs, Kibana rule definitions |
| `scripts/` | Bring-up, health check, IOS CLI, rollback and demo scripts |
| `docs/evidence/` | Raw outputs, summaries and sanitised captures |

Secrets live only in the git-ignored `.env` and rendered git-ignored config
files (`elk/config/filebeat.yml`, `monitoring/config/snmp.yml`), all mode 600.
Sanitised IOS configs are in `scripts/ios/`; real configs with secrets are in
`~/lab-backups/` (outside the repo, mode 600).
