# PROJECT BRIEF — HIDS/NIDS Monitoring Platform (ENIT GRS & Cloud Monitoring, Theme 1)

> **Corrections applied 2026-11-24 (agreed with the project owner):**
> - §2: network is **VMware VMnet8 NAT** (`192.168.29.0/24`); no Virtual Network
>   Editor change, no adapter change on Kali.
> - §4: "isolated host-only network" replaced by **"policy-contained lab segment
>   on VMnet8"**. Containment wording used in the report:
>   *"The lab is deployed on VMware's VMnet8 NAT network (192.168.29.0/24) and
>   shares that subnet with the host, the NAT gateway, and the Kali VM.
>   Containment is enforced by policy, not topology: attacks and scans only target
>   the lab IPs (R1 .20, Windows victim .21); the routers carry no default route;
>   the Windows victim has a static IP with no default gateway; no NAT or
>   masquerade rules are created for lab traffic; nothing is bridged to the
>   physical LAN."*

> **Corrections applied 2026-11-25 (agreed with the project owner):**
> - The victim moved off VMnet8 onto a dedicated segment: **VirtualBox Host-Only
>   `192.168.56.0/24`**, reached through R1 `Fa2/0` (`192.168.56.2`) and a GNS3
>   Cloud node bound to the host's "Ethernet 2" adapter. The victim address is
>   now **`192.168.56.21`**; the old `192.168.29.21` no longer exists.
> - The existing FLARE-VM is reused **as-is**: Adapter 1 keeps VirtualBox NAT
>   (`10.0.2.15`), Adapter 2 keeps `192.168.56.21/24` with no gateway and no DNS.
>   Its disk is never modified or migrated.
> - **Containment deviation that must appear in the report:** because Adapter 1
>   keeps NAT, the victim itself is **not** internet-contained. The
>   policy-contained segment covers VMnet8 and `192.168.56.0/24`; Adapter 1 is
>   never a target.
> - Everything else above still applies: VMnet8 unchanged, no VMware Virtual
>   Network Editor change, Kali `eth0` untouched, routers without a default
>   route, no NAT/masquerade for lab traffic.

You are my hands-on engineering assistant inside a Kali Linux VM. Help me build, test, and document the project below. Work step by step, verify each step, and keep everything reproducible and report-ready.

## 1. Context

- University project, ENIT (3rd year Telecommunications), course "Gestion de Réseaux et de Services & Cloud Monitoring".
- Deliverables: technical report + live demo (7 course sessions, ~3h each). Report structure: introduction, project presentation, cahier des charges (functional / non-functional requirements), realization (environment, methodology, tests and results with screenshots), conclusion, bibliography, annexes.
- Goal: design and deploy a network + host intrusion detection and monitoring platform on a virtual lab, show it detecting real attack simulations, and expose KPIs on dashboards.

## 2. Lab environment

- Host: Windows 10, 20 GB RAM, VMware Workstation, GNS3 (Dynamips routers, no GNS3 VM).
- VM 1: **Kali Linux** (this machine), ~12 GB RAM, Docker installed. Runs the whole monitoring stack + Suricata + attack tools.
- VM 2: **Windows 10 victim VM**, ~3 GB RAM (power it off when not testing). Runs Wazuh agent + Sysmon.
- GNS3 topology on the host: 3 Cisco IOS routers (c7200 or c3725), OSPF, one switch, a **Cloud node bound to VMnet8** so the topology and both VMs share one network.
- Network: everything stays on the existing **VMnet8 (NAT)** — do NOT modify VMware's Virtual Network Editor and do NOT add or change Kali's adapters; Kali must keep normal internet access. Discover the real subnet first (`ip a` on Kali, `ipconfig` on host/Windows VM). Host is .1, NAT gateway is .2. The GNS3 Cloud node is bound to the VMware VMnet8 adapter; R1 gets a static IP outside VMware's DHCP range (usually .128–.254, e.g. .20). Use the real addresses wherever this brief says 'lab IP'. Attacks target only the lab IPs (Windows VM and routers), never the gateway, the host, or anything outside the subnet.
- RAM is tight: Elasticsearch and the Wazuh indexer must each use a capped heap (1–2 GB). Tell me if memory is the bottleneck before starting more containers.

## 3. Architecture and tool choices (already decided — do not re-debate)

| Role | Tool |
|---|---|
| NIDS | **Suricata** on Kali, sniffing Kali's NAT interface (promiscuous mode), EVE JSON output |
| HIDS | **Wazuh** (official single-node Docker stack: manager, indexer, dashboard); agents on the Windows VM and on Kali |
| Traffic KPI pipeline | **tshark → JSON → Filebeat (or Logstash) → Elasticsearch → Kibana** |
| Suricata logs | EVE JSON → Filebeat → Elasticsearch → Kibana (Suricata Filebeat module) |
| Network/SNMP monitoring | **Prometheus + snmp_exporter + Grafana** (SNMPv2c on the routers) |
| Network security services | Cisco ACLs, DHCP and TFTP on the routers, optionally FreeRADIUS/TACACS+ and IPsec VPN if time allows |
| QoS / failure module | Ostinato and iperf3 for load, `tc netem` for impairment, OSPF link-failure tests in GNS3, Wireshark/tshark analysis |
| Attack simulation | nmap, Hydra, a few safe Atomic Red Team tests |
| Cloudification | **Out of scope** (optional bonus only if everything else is finished) |

Practical constraint: two search engines run side by side (Wazuh's OpenSearch-based indexer and Elasticsearch for ELK). **Avoid port conflicts** — e.g. remap Elasticsearch to 9201 and Kibana to 5602 on the host, or place each stack on its own Docker network with distinct published ports. Elasticsearch 8 enables TLS and auth by default; plan certificates/credentials early and store secrets in a `.env` file (git-ignored).

## 4. Requirements

**Functional**
- Detect network attacks (port scans, SSH/RDP brute force, suspicious traffic) via Suricata.
- Detect host events (failed logons, file integrity changes, new processes, privilege use) via Wazuh.
- Centralize and index logs; searchable dashboards in Kibana, Wazuh dashboard, and Grafana.
- Collect SNMP metrics from routers (interface traffic, errors, CPU, up/down).
- Send an email (or webhook) notification on high-severity alerts.
- QoS module: generate controlled traffic, inject failures, measure delay, jitter, loss, and OSPF convergence time.

**Non-functional**
- Reproducible: the whole stack comes up from `docker compose up` plus documented steps.
- Performance: runs within the RAM budget above; dashboards refresh in under ~10 s.
- Reliability: services restart automatically; data volumes persist.
- Security of the lab itself: **policy-contained lab segment on VMnet8**, no default credentials left, secrets not committed.

## 5. KPIs to implement (define each one precisely with a formula and data source)

- Detection rate per attack scenario (detected / executed).
- Mean time to detect (attack start → alert timestamp).
- Alerts per source (Suricata vs Wazuh) over time, and by severity.
- False-positive count (alerts on benign traffic during a baseline run).
- Network: throughput per interface, packet loss, one-way delay and jitter, OSPF convergence time.
- Platform health: CPU/RAM of the stack, ingestion rate (events/s).

## 6. Work plan (follow this order; stop for my confirmation at the end of each phase)

1. **Foundations** — Kali update, Docker + Compose, project folder and git repo, network interfaces, IP plan, verify Kali ↔ GNS3 topology ↔ Windows VM connectivity (ping).
2. **Topology and network services** — help me configure the routers (OSPF, SNMPv2c, DHCP, TFTP, ACLs, SSH). Provide the exact IOS config snippets; I paste them into the routers.
3. **Wazuh** — deploy the single-node stack in Docker, deploy agents (Windows VM + Kali), enable file integrity monitoring and Sysmon log collection, write 2–3 custom rules.
4. **Suricata** — install, configure interface and `HOME_NET`, enable ET Open rules, add 2–3 custom rules, confirm EVE JSON output.
5. **ELK pipeline** — Elasticsearch + Kibana + Filebeat in Docker, ingest Suricata EVE and tshark JSON, build Kibana dashboards (traffic KPIs, alerts overview).
6. **Prometheus + Grafana** — snmp_exporter config for the Cisco routers (generate the module from the right MIBs), Grafana dashboards for interface/CPU metrics.
7. **Attack simulations** — run each scenario, record detections, timestamps, and screenshots; map detections to MITRE ATT&CK technique IDs.
8. **QoS module** — traffic generation, failure injection, convergence and jitter measurements; graphs.
9. **Alerting + polish** — email notification, dashboard cleanup, demo script (a 10-minute run-through).
10. **Documentation** — final architecture diagram, results tables, report-ready notes.

## 7. Attack scenarios (lab only, against my own VMs and routers)

1. nmap SYN and service scan of the Windows VM and R1 → expect Suricata alerts.
2. Hydra SSH brute force against a router/Linux target and failed RDP/SMB logins on Windows → expect Wazuh authentication-failure alerts and Suricata brute-force alerts.
3. File integrity change in a monitored test folder on the Windows VM → expect Wazuh FIM alert.
4. A few benign Atomic Red Team tests (e.g., discovery commands, scheduled-task creation) → expect Wazuh/Sysmon alerts.
5. Baseline benign traffic run to count false positives.

## 8. Rules for you (the agent)

- **Scope**: attacks only inside this isolated lab against the systems listed above. Refuse anything pointed at other hosts, my real LAN, or the internet.
- Do not run destructive or persistent actions on any machine without asking first; the Windows VM should be snapshotted before tests.
- Explain what a command does before running anything with side effects (firewall changes, services, container volumes).
- Prefer small, verified steps: after each change run a check (e.g., `curl` the service, show the container logs, show an alert in the index) and show me the output.
- Keep a `docs/runbook.md` with every command that worked, a `docs/problems.md` for errors and fixes, and save evidence (screenshots, alert JSON samples) in `docs/evidence/` with descriptive names — I will reuse them in the report.
- Keep configs in git: `docker-compose.yml`, `.env.example`, `suricata/`, `filebeat/`, `prometheus/`, `grafana/`, `wazuh/`, `scripts/`.
- Never commit secrets, passwords, or certificates.
- When a decision is genuinely mine (e.g., RAM trade-offs, which optional service to add), give me 2 options with a recommendation, then wait.
- If something in this brief conflicts with reality (version change, missing package), tell me and propose a fix rather than silently deviating.

## 9. First task

Start with Phase 1. Inspect the current state of the VM (OS version, RAM, disk, Docker, network interfaces) and report it. Then propose the exact IP plan and the commands to bring up and verify connectivity. Do not install anything until I confirm.
