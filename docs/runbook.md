# Runbook — commands that worked

Every command below was executed on this Kali VM and verified. Keep this file
append-only: add a dated section per phase, with the verification output.

---

## 0. Recorded environment (2026-11-24)

| Item | Value |
|---|---|
| OS | Kali GNU/Linux Rolling 2026.1, kernel 7.1.5+kali-amd64 |
| Platform | VMware Workstation VM, 8 vCPU (i7-1165G7), VT-x |
| RAM | **11.37 GiB total**, 1.8 GiB used, 9.4 GiB available |
| Swap | 7.8 GiB, unused |
| Disk | 189 G total, 108 G used, **72 G free (61 %)** |
| NICs | `eth0` e1000 `192.168.29.129/24` (VMnet8 NAT); `eth1` e1000 up, **unused, untouched** |
| Gateway / DNS | `192.168.29.2` |
| DHCP | server `192.168.29.254`, pool `.128–.253`, lease 1800 s |
| Host adapter | `192.168.29.1` (`00:50:56:c0:00:08`) |
| Docker | 28.5.2+dfsg4, Compose 2.40.3, buildx 0.29.1, root `/var/lib/docker`, overlay2, cgroup v2/systemd |
| Tooling present | tshark 4.6.4, nmap 7.98, hydra 9.7, arp-scan 1.10, tcpdump, jq 1.8.2, git 2.53 |
| Missing | suricata (repo: 8.0.8), iperf3 (3.22), filebeat (needs Elastic repo), ostinato (no Kali pkg) |

Heap caps (must be logged here when the stacks are deployed):

| Service | Heap cap | Configured in |
|---|---|---|
| Elasticsearch | _pending (1–2 GB, Phase 5)_ | `docker-compose.yml` / `jvm.options` |
| Wazuh indexer | **1024 MB** (`-Xms1024m -Xmx1024m`, verified in the running JVM) | `.env` → `WAZUH_INDEXER_HEAP_MB` → `OPENSEARCH_JAVA_OPTS` in `docker-compose.yml` |

---

## 1. Phase 1 — inspection (read-only)

```bash
cat /etc/os-release; uname -a; hostnamectl
free -h; swapon --show; lscpu | grep -E "Model name|^CPU\(s\)|Hypervisor"
df -hT; lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT
ip -br addr; ip route; ip -d link show
ss -tulpn
nmcli -f DHCP4 dev show eth0          # DHCP server/lease options
ip neigh show dev eth0
```

Findings: see `docs/ip-plan.md`. `eth1` has carrier but no IP/profile and is not
used by this project.

---

## 2. Phase 1 — NIDS visibility test (Step 2)

```bash
# baseline (promisc off)
tshark -i eth0 -a duration:45 -q -w /tmp/base.pcapng
capinfos -c /tmp/base.pcapng
tshark -r /tmp/base.pcapng -T fields -e eth.src -e eth.dst -e ip.src -e ip.dst \
       -e _ws.col.Protocol -e _ws.col.Info

# promiscuous test (revert afterwards)
sudo ip link set eth0 promisc on
tshark -i eth0 -a duration:12 -q -w /tmp/promisc.pcapng
sudo ip link set eth0 promisc off
```

Result: learning switch — only Kali-sourced, Kali-destined and broadcast frames
are visible. Full analysis: `docs/evidence/step2-visibility-findings.md`.

Note: run `tshark` **without** `sudo` (user is in the `wireshark` group).
`sudo tshark -w file` fails with `Permission denied` because tshark drops
privileges after opening the file — see `docs/problems.md`.

---

## 3. Phase 1 — Docker (Step 3)

```bash
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io docker-compose docker-buildx
sudo systemctl enable --now docker
sudo usermod -aG docker lali
```

Verified:

```
docker --version          → Docker version 28.5.2+dfsg4, build 9cc6dea35e9a963f281434761c656fba4ac43aed
docker compose version    → Docker Compose version 2.40.3-3
docker buildx version     → github.com/docker/buildx 0.29.1+ds1 0.29.1+ds1-4
systemctl is-enabled docker → enabled
systemctl is-active docker  → active
docker info               → Server 28.5.2+dfsg4 | driver=overlay2 | cgroup=systemd | root=/var/lib/docker
docker run --rm hello-world → image pulled and container ran
```

### `/etc/docker/daemon.json`

```json
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "default-address-pools": [ { "base": "10.201.0.0/16", "size": 24 } ]
}
```

```bash
jq . /tmp/opencode/daemon.json >/dev/null && echo "JSON valid"
sudo install -m 0644 /tmp/opencode/daemon.json /etc/docker/daemon.json
sudo systemctl restart docker
sudo docker info --format '{{.LoggingDriver}} | pool={{range .DefaultAddressPools}}{{.Base}}/{{.Size}} {{end}}'
# → json-file | pool=10.201.0.0/16/24
sudo docker network create pooltest
sudo docker network inspect pooltest --format '{{range .IPAM.Config}}{{.Subnet}}{{end}}'
# → 10.201.1.0/24
sudo docker network rm pooltest
```

Address pool `10.201.0.0/16` is deliberately disjoint from `192.168.29.0/24`
(VMnet8) and `10.0.0.0/24` (router interlinks). `docker0` came up as
`10.201.0.1/24`.

**Group membership**: `lali` was added to `docker`, but the running shell keeps
its old groups. Use `sudo docker …` or start a new login session (`newgrp docker`).

---

## 4. Phase 1 — project tree and git (Step 4)

```bash
mkdir -p ~/hids-nids-lab/{docs/evidence,scripts,suricata,filebeat,prometheus,grafana,wazuh}
cd ~/hids-nids-lab
cp /tmp/opencode/phase1/base.pcapng      docs/evidence/eth0-baseline-45s.pcapng
cp /tmp/opencode/phase1/promisc2.pcapng  docs/evidence/eth0-promisc-own-traffic-12s.pcapng
cp .env.example .env && chmod 600 .env   # then fill in real secrets (git-ignored)
git init -b main
git add -A && git commit -m "phase1: lab foundation, IP plan, docker, NIDS visibility evidence"
```

Port map locked for later phases (avoids Wazuh ↔ ELK collisions):

| Service | Port | Service | Port |
|---|---|---|---|
| Wazuh dashboard | 443 | Kibana | 5602 |
| Wazuh indexer | 9200 | Grafana | 3000 |
| Wazuh manager | 1514/1515/55000, 514/udp | Prometheus | 9090 |
| Elasticsearch 8 | **9201** | snmp_exporter | 9116 |

---

## 5. Phase 1 — connectivity (Step 5)

Superseded by §7: Kali's lab routes are now installed by the NetworkManager
dispatcher, not by hand.

```bash
# one-time install of the persistent route helper (details in §7)
sudo install -o root -g root -m 0755 \
  scripts/networkmanager/90-lab-routes /etc/NetworkManager/dispatcher.d/90-lab-routes

# lab-only reachability — never .1, .2, .254, .56.1 or .56.100
ping -c3 192.168.29.20
ping -c3 192.168.56.21      # victim, via R1 Fa2/0
ping -c3 1.1.1.1            # R1 loopback, once OSPF/static is up
traceroute -n 192.168.56.21
tshark -i eth0 -f "host 192.168.29.20" -c 6
```

---

## 6. Phase 2 — router services (2026-11-25, verified)

### 6.1 Bootstrap access

GNS3 routers had no enable secret and vty landed in user exec. One console
block per router, typed once:

```
conf t
line vty 0 4
 privilege level 15
end
write
```

From then on everything is automated. Telnet (port 23) is **disabled** at the
end of this phase; only SSH remains.

### 6.2 TFTP server on Kali (config push + backups)

```bash
sudo apt-get install -y tftpd-hpa
sudo mkdir -p /etc/systemd/system/tftpd-hpa.service.d
printf '[Service]\nEnvironment=TFTPD_OPTS=--create\n' \
  | sudo tee /etc/systemd/system/tftpd-hpa.service.d/override.conf
sudo systemctl daemon-reload && sudo systemctl restart tftpd-hpa
# root: /var/lib/tftpboot ; --create allows router uploads
```

### 6.3 Driver used

`scripts/ios_cli.py` — pexpect driver, reads one command per line, answers
`[confirm]` / `Destination filename` / `Address or name of remote host`.

```bash
set -a; . ./.env; set +a          # exports SSH_PASS, VTY_PASS, SNMP_COMMUNITY
python3 scripts/ios_cli.py 192.168.29.20 /tmp/cmds.txt --name R1 --ssh --log out.log
```

`--ssh` uses `sshpass` + `$SSH_USER`; without it the driver uses telnet and
`$VTY_PASS`. Both variables have **no defaults** — the driver refuses to run if
the relevant one is unset, so no credential is ever hard-coded. Note:
`ssh … < cmds` does **not** work — IOS closes the vty at stdin EOF before
running the buffer. Use the pexpect driver.

### 6.4 Applied configuration

| File | Applies to |
|---|---|
| `scripts/ios/R1.cfg` / `R2.cfg` / `R3.cfg` | sanitised full running-config (secrets replaced) |
| `scripts/ios/r1-services.cmd` | SNMP, NTP, syslog, ACL 20/30/120, DHCP, banner, timestamps |
| `scripts/ios/r2-services.cmd`, `r3-services.cmd` | same minus LAN/DHCP |
| `scripts/ios/loopback-R*.cmd` | `Loopback0` `/32` + `ip ospf 1 area 0` |
| `scripts/ios/vty-lockdown.cmd` | `login local`, `access-class 20 in`, `transport input ssh` |

Real secrets live only in `~/lab-backups/R*-final.cfg` (mode 600) and in the
git-ignored `.env`. Raw TFTP backups: `docs/evidence/before/`.

### 6.5 RSA keys — the command is in **config** mode

`crypto key generate rsa` is a global-configuration command. At exec (`R1#`)
IOS only offers `crypto key lock|unlock`, which reads as "command missing".
Also requires a domain name first:

```
conf t
ip domain name lab.local
crypto key generate rsa modulus 2048
end
```

### 6.6 Verified results

```
R1# show ip ospf neighbor
3.3.3.3  1  FULL/DR   10.0.0.9   FastEthernet0/1
2.2.2.2  1  FULL/DR   10.0.0.2   FastEthernet0/0
# R2 and R3 likewise: 6 adjacencies total, all FULL

ping 1.1.1.1 / 2.2.2.2 / 3.3.3.3   → 3/3, 0 % loss each
```

| Check | Command | Result |
|---|---|---|
| SSH up, telnet down | `nc -z host 22` / `23` | 22 open, 23 closed on all three |
| SSH login | `ssh admin@… "show ip ssh"` | `SSH Enabled - version 2.0` |
| SNMPv2c | `snmpget -v2c -c $SNMP_COMMUNITY -On host 1.3.6.1.2.1.1.1.0` | IOS 15.3(3)XB12 string returned |
| NTP | `show ntp status` | R1/R2/R3 `synchronized, reference is 192.168.29.129` |
| Syslog | config change on R1 | `%SYS-5-CONFIG_I` in `/var/log/lab/routers.log` |
| DHCP | `nmap --script broadcast-dhcp-discover -e eth0` | R1 offers `.60`, router `.20`, DNS `.2` |

SNMP is ACL-restricted to `192.168.29.129` (ACL 30). VTY is ACL 20 (same host),
`login local`, SSH-only. LAN ingress ACL 120 drops traffic to `.1`, `.2`, `.254`.

### 6.7 Kali-side services added

```bash
sudo apt-get install -y chrony rsyslog sshpass
# chrony: serve the lab
printf 'allow 192.168.29.0/24\nallow 10.0.0.0/24\nlocal stratum 10\n' \
  | sudo tee -a /etc/chrony/chrony.conf
sudo systemctl enable --now chrony

# rsyslog: receive router logs
# /etc/rsyslog.d/10-lab.conf  → imudp 514 → /var/log/lab/routers.log
sudo systemctl enable --now rsyslog
```

R2/R3 source NTP packets from `10.0.0.x`, so `allow 10.0.0.0/24` is required —
without it `chronyc` rejects them and the routers stay at stratum 16.


---

## 7. Phase 1b — victim segment `192.168.56.0/24` (2026-11-25, verified)

The victim is the existing FLARE-VM in VirtualBox, unchanged on disk. It keeps
two adapters: Adapter 1 NAT (`10.0.2.15`, gateway `10.0.2.2`, untouched) and
Adapter 2 Host-Only (`192.168.56.21/24`, no gateway, no DNS).

### 7.1 GNS3 side

R1 (c7200) gained a second `NM-1FE-TX` in slot 2 → `Fa2/0`:

```
interface FastEthernet2/0
 ip address 192.168.56.2 255.255.255.0
 duplex full
 ip ospf 1 area 0
```

`Fa2/0` stays **passive** in OSPF (`passive-interface default`, with
`no passive-interface` only on `Fa0/0`/`Fa0/1`), so the victim subnet is
advertised without forming adjacencies.

### 7.2 The Cloud2 trap (P10)

Cloud2's port list had `Ethernet` (disconnected Realtek) at index 0 and
`Ethernet 2` (VirtualBox Host-Only) at index 1; the `Fa2/0` link sat on port 0.
Result: link up/up, `0 packets input`, output climbing, nothing on the wire.

Read the mapping straight out of the project file:

```powershell
$p = "$env:USERPROFILE\GNS3\projects\<project>\<project>.gns3"
$j = Get-Content $p -Raw | ConvertFrom-Json
$j.topology.nodes | Where-Object { $_.node_type -eq 'cloud' } |
  ForEach-Object { $_.name; $_.properties.ports_mapping | Format-Table }
```

Fix: remove `Ethernet` from Cloud2 (or move the link to port 1), then restart
the cloud node so uBridge reopens the device.

### 7.3 Windows host checks

```powershell
& "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" list hostonlyifs
& "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" showvminfo "Flare VM" |
  Select-String "NIC 1|NIC 2"
& "C:\Program Files\Wireshark\dumpcap.exe" -D
Get-NetAdapter -Name "Ethernet 2" | Format-List Name,InterfaceGuid,MacAddress,Status
```

Recorded: host-only adapter `192.168.56.1/24`, MAC `0a:00:27:00:00:0e`, GUID
`{8A249275-6E2D-49A9-8D79-EEF127A04312}`, DHCP `.100`, pool `.101–.254`; VM NIC 2
MAC `080027173DD9`. Only **one** host-only adapter exists.

### 7.4 Victim route (persistent, NAT default untouched)

```cmd
route add 192.168.29.0 mask 255.255.255.0 192.168.56.2 -p
route add 10.0.0.0    mask 255.255.255.0 192.168.56.2 -p
route print -4
```

Needs an **elevated** prompt (`The requested operation requires elevation`
otherwise). A `/24` beats `/0`, so `0.0.0.0/0 → 10.0.2.2` stays in effect.

### 7.5 Kali routes — persistent

`scripts/networkmanager/90-lab-routes` is installed to
`/etc/NetworkManager/dispatcher.d/`. It runs on `eth0` `up` / `dhcp4-change`
and installs:

```
10.0.0.0/24     via 192.168.29.20
192.168.56.0/24 via 192.168.29.20
2.2.2.2/32      via 192.168.29.20
3.3.3.3/32      via 192.168.29.20
```

Proved by deleting a route and re-running the script:

```bash
sudo ip route del 192.168.56.0/24 via 192.168.29.20
sudo /etc/NetworkManager/dispatcher.d/90-lab-routes eth0 up
ip route show | grep 192.168.56
journalctl -t lab-routes --no-pager | tail -1
# → installed lab routes via 192.168.29.20 on eth0
```

### 7.6 Verified results

```
Kali → 192.168.56.21    4/4, 0 % loss, 13–20 ms
traceroute              1 192.168.29.20   2 192.168.56.21
R1   → 192.168.56.21    4/5 (first packet = ARP)
R1   → 192.168.56.1     0/5 (Windows firewall, by design)
host → 192.168.56.21    4/4
R1 Fa2/0 counters       input 7→13, output 342→347 during the tests
R1 OSPF                 2/2 neighbours FULL/DR (R2 Fa0/0, R3 Fa0/1)
```

`.1` (Windows host) and `.100` (VBox DHCP) are never targets. `check-lab.sh`
verifies the four routes, the dispatcher, and reachability of `.20`, `.56.2`
and `.56.21`.

---

## 8. Phase 3 — Wazuh single-node (2026-11-26, verified)

Three containers from the official 4.13.0 single-node layout:

| Container | Image | Published on |
|---|---|---|
| `wazuh.manager` | `wazuh/wazuh-manager:4.13.0` | `192.168.29.129:1514` (agent), `:1515` (enrolment), `:55000` (API) |
| `wazuh.indexer` | `wazuh/wazuh-indexer:4.13.0` | `192.168.29.129:9200`, plus `127.0.0.1:9200` |
| `wazuh.dashboard` | `wazuh/wazuh-dashboard:4.13.0` | `192.168.29.129:443`, plus `127.0.0.1:443` |

Nothing is published on `0.0.0.0`: the stack is reachable from the lab
(`192.168.29.0/24`) and from Kali itself, not from the physical LAN.

### 8.1 Bring-up

```bash
cd ~/hids-nids-lab
cp .env.example .env && chmod 600 .env     # fill the WAZUH_* passwords first
./scripts/wazuh-init.sh                    # bcrypt hashes + wazuh.yml + TLS certs
sudo docker compose up -d
./scripts/wazuh-post-up.sh                 # shared-group ownership (P14)
```

`wazuh-init.sh` is idempotent: it re-renders the two secret files from `.env`
and skips certificate generation when `wazuh/config/wazuh_indexer_ssl_certs/`
is already populated. All generated material is git-ignored.

### 8.2 Health checks that passed

```bash
curl -sk -u "admin:$WAZUH_INDEXER_PASSWORD" \
  https://192.168.29.129:9200/_cluster/health?pretty   # status: green, 9 shards
curl -sk -u "wazuh-wui:$WAZUH_API_PASSWORD" -X POST \
  "https://127.0.0.1:55000/security/user/authenticate?raw=true"   # HTTP 200 + JWT
curl -sk -o /dev/null -w '%{http_code}\n' https://127.0.0.1:443/app/login   # 200
sudo docker exec hids-nids-lab-wazuh.manager-1 /var/ossec/bin/wazuh-control status
sudo docker exec hids-nids-lab-wazuh.manager-1 /var/ossec/bin/agent_control -l
```

Result: indexer **green**, API **200**, dashboard login page **200**, manager
daemons up (`analysisd`, `remoted`, `syscheckd`, `logcollector`, `modulesd`,
`db`, `execd`, `authd`, `monitord`), Filebeat shipping alerts.

Actual heap, read from the running JVM:

```
-Xms1024m -Xmx1024m
```

Container RSS after start: indexer ≈1.7 GiB, manager ≈0.5 GiB, dashboard
≈0.2 GiB; host still had ≈6.9 GiB available.

### 8.3 Kali agent (ID 001)

```bash
# repo pinned to the manager's version (P12)
sudo apt-get install -y --allow-downgrades wazuh-agent=4.13.0-1
sudo apt-mark hold wazuh-agent
sudo systemctl enable --now wazuh-agent
```

Enrolment verified in `/var/ossec/logs/ossec.log`:

```
wazuh-agentd: INFO: Valid key received
wazuh-agentd: INFO: (4102): Connected to the server ([192.168.29.129]:1514/tcp).
```

`agent_control -l` → `ID: 001, Name: Lali, IP: any, Active`, group `default`.

### 8.4 Centralized configuration and custom rules

| File | Container path | Purpose |
|---|---|---|
| `wazuh/config/wazuh_cluster/wazuh_manager.conf` | `/wazuh-config-mount/etc/ossec.conf` | manager config (upstream) |
| `wazuh/config/wazuh_cluster/local_rules.xml` | `/var/ossec/etc/rules/local_rules.xml` | rules 100100–100102 |
| `wazuh/config/wazuh_cluster/agent-default.conf` | `/var/ossec/etc/shared/default/agent.conf` | Linux agents: realtime FIM on `/home/lali/labtest` |
| `wazuh/config/wazuh_cluster/agent-windows.conf` | `/var/ossec/etc/shared/windows/agent.conf` | Windows agents: Sysmon + Security + PowerShell, realtime FIM on `C:\Users\Public\labtest` and `hosts` |

Custom rules:

| ID | Level | Trigger |
|---|---|---|
| 100100 | 8 | Sysmon event 1 for `whoami/systeminfo/nltest/quser/net(1)` (T1033/T1087/T1082) |
| 100101 | 10 | FIM change/add under a path matching `labtest` (base 550/554) |
| 100102 | 12 | 5 × Windows 4625 (base 60122) in 120 s (T1110) |

Validated with `wazuh-analysisd -t` (exit 0) and by a live trigger.

### 8.5 FIM test (proves rule 100101 end to end)

```bash
echo "fim test" >> /home/lali/labtest/fim-test.txt
touch /home/lali/labtest/new-file.txt
```

Alerts observed in `/var/ossec/logs/alerts/alerts.json` within seconds:

```
rule 100101 level 10 | Lab FIM: monitored file changed or created in the labtest folder
    /home/lali/labtest/fim-test.txt        | modified | md5 0076240e
    /home/lali/labtest/new-file-*.txt      | added    | md5 d41d8cd9
```

### 8.6 Windows agent (FLARE-VM)

WinRM is reachable on the victim (`5985`, `5986` open; `445` open, `22`/`3389`
closed), but no credential was available on Kali. Two paths:

**A. One command in the VM (used for this lab).** On Kali:

```bash
./scripts/windows/serve-bootstrap.sh --bg
# renders /tmp/opencode/wazuh-bootstrap/bootstrap.ps1 from .env
# (password substituted, file mode 600, served for at most 1 h)
```

In the FLARE-VM, open **PowerShell as Administrator** and run:

```powershell
iwr http://192.168.29.129:8000/bootstrap.ps1 -UseBasicParsing | iex
```

The bootstrap creates a dedicated local admin `labadmin` (password from `.env`,
existing accounts untouched), sets `LocalAccountTokenFilterPolicy=1`, ensures
WinRM, installs the agent pinned to `wazuh-agent-4.13.0-1.msi`, enrols it into
the `windows` group, creates `C:\Users\Public\labtest` and reports Sysmon.

**B. Manual MSI.** `scripts/windows/install-wazuh-agent.ps1` does the same
agent install without creating the management account.

After either path, verify from Kali:

```bash
sudo docker exec hids-nids-lab-wazuh.manager-1 /var/ossec/bin/agent_control -l
sudo docker exec hids-nids-lab-wazuh.manager-1 /var/ossec/bin/agent_groups -l -i 003
```

### 8.7 Windows agent — result (verified)

The bootstrap ran in the VM and created `labadmin` (password in `.env`); WinRM
`5985` authenticates with NTLM as `PFA\labadmin`. The VM already had an older
Wazuh agent, so the MSI preserved `ossec.conf` pointing at `192.168.0.166` plus
a stale `002 PFA` key (P18). Both addresses were changed to `192.168.29.129`,
`client.keys` was removed, and the agent re-enrolled:

```
ID: 003, Name: FLARE-VM, IP: any, Active
Operating system: Microsoft Windows 10 Home
Client version:   Wazuh v4.13.0
Group:            windows (1)
WazuhSvc: Running   Sysmon64: Running
```

Centralized group config applied: agent log shows
`Analyzing event log: 'Microsoft-Windows-Sysmon/Operational'`, `Security`,
`Microsoft-Windows-PowerShell/Operational`, FIM frequency 300 s, realtime on
`c:\users\public\labtest` and `C:\Windows\System32\drivers\etc\hosts`.

Live alerts from agent 003:

```
rule 100101 level 10 | c:\users\public\labtest\win-fim-003.txt | added / modified
rule 100100 level 8  | whoami.exe / systeminfo.exe via Sysmon event 1
```

Rule 100102 (5×4625/120 s) is loaded but needs a Phase 7 logon-failure scenario.
The `windows` group needed the rootcheck databases copied from `default/`
(`scripts/wazuh-post-up.sh` now does this automatically; see the note in P14).
The one-shot HTTP bootstrap server was stopped and the rendered script (which
contained the password) deleted; it can be regenerated at any time.

Raw evidence: `docs/evidence/phase3-wazuh-windows.txt`.

## 9. Phase 4 — Suricata NIDS on Kali (2026-11-26, verified)

### 9.1 Install and rule feed

```bash
sudo apt-get install -y suricata suricata-update     # 1:8.0.8-1 / 1.3.8
sudo suricata-update                                  # ET Open via Kali's NAT
```

This uses Kali's existing internet path only to download signatures. It does
not alter the topology, IP plan, default route or any firewall rule.

### 9.2 Lab configuration (idempotent)

`scripts/suricata-deploy.sh` backs up `/etc/suricata/suricata.yaml` to
`.labbak` and applies, on every run:

- `HOME_NET = [192.168.29.0/24, 192.168.56.0/24, 10.0.0.0/24, 1.1.1.1/32,
  2.2.2.2/32, 3.3.3.3/32]` — lab segments and the three router loopbacks.
- `EXTERNAL_NET = any` — otherwise Kali-sourced traffic (Kali is inside
  `HOME_NET`) would not match `-> $HOME_NET` rules.
- `af-packet` on `eth0` with `disable-promisc: no` (kernel reports
  `promiscuity 8`).
- `rule-files` includes `/etc/suricata/rules/local.rules`, installed from
  `suricata/rules/local.rules`.
- Validates with `suricata -T` before enabling/starting the service.

Three lab-only signatures (SIDs 900001–900003) detect a TCP SYN sweep, XMAS
scan and ICMP echo sweep. Each is thresholded to avoid alert floods.

### 9.3 Verification (lab IPs only)

```bash
ping -c 12 -i 0.2 192.168.29.20          # R1 — ICMP sweep
sudo nmap -sS -F -n 192.168.56.21        # victim — SYN scan
sudo nmap -sX -F -n 192.168.56.21        # victim — XMAS scan
sudo python3 - <<'PY'
import json
for line in open('/var/log/suricata/eve.json'):
    d=json.loads(line)
    a=d.get('alert',{})
    if a.get('signature_id') in (900001,900002,900003):
        print(d['timestamp'], a['signature_id'], d.get('src_ip'), '->', d.get('dest_ip'))
PY
```

Result: all three local SIDs fired (900001 ×5, 900002 ×1, 900003 ×1); ET scan
rules for MSSQL/MySQL/PostgreSQL also fired from the SYN scan. Latest startup:
`53607 rules successfully loaded, 0 rules failed, 0 rules skipped`.
Suricata RSS ≈ 488 MB; the stack from Phase 3 remains unaffected.

### 9.4 Visibility boundary — important for the report

Promiscuous mode works (`promiscuity 8` on `eth0`), but the vNIC only receives
frames the virtual switch delivers to this VM: **Kali-sourced, Kali-destined
and broadcast traffic**. Router-to-router traffic (OSPF adjacencies,
reconvergence, QoS marking) is **not visible** here and must be evidenced from
GNS3 link captures, not from a Suricata live capture. Do not claim NIDS
coverage of transit links.

### 9.5 Handoff to Phase 5

EVE JSON at `/var/log/suricata/eve.json` is the filebeat input for the ELK
pipeline. No Logstash. Keep `suricata.service` enabled; a `suricata-update`
refresh does not overwrite the local rules or the customized YAML.

Raw evidence: `docs/evidence/phase4-suricata-checks.txt`,
`docs/evidence/phase4-suricata.md`.

## 10. Phase 5 — ELK pipeline (2026-11-26)

### 10.1 Design (Filebeat only, NO Logstash)

| Service | Version | Host port(s) | Notes |
|---|---|---|---|
| Elasticsearch | 8.19.0 | `192.168.29.129:9201`, `127.0.0.1:9201` | single node, security on, HTTP TLS off, heap 1024 MB |
| Kibana | 8.19.0 | `192.168.29.129:5602`, `127.0.0.1:5602` | auth via `kibana_system` |
| Filebeat | 8.19.0 | none | container, reads two JSON logs, writes to ES directly |

Separate compose project `hids-nids-elk` in `docker-compose.elk.yml`: the Wazuh
stack (`hids-nids-lab`) is not modified. No port is bound to `0.0.0.0`. Filebeat
has two `filestream` inputs with `ndjson` parsing:

- `/var/log/suricata/eve.json` (bind mount) → `suricata-%{+yyyy.MM.dd}`
- `/var/ossec/logs/alerts/alerts.json` (read-only mount of the Wazuh named
  volume) → `wazuh-elk-%{+yyyy.MM.dd}`

Routing uses `output.elasticsearch.indices` with `when.equals.event.dataset`;
ILM/template setup is disabled and dynamic mappings are used (lab scope).

Secrets live only in git-ignored `.env` and the rendered
`elk/config/filebeat.yml` (mode 600). `KIBANA_ENCRYPTION_KEY` must be ≥ 32
characters (`openssl rand -hex 16`) and is passed to Kibana as
`XPACK_ENCRYPTEDSAVEDOBJECTS_ENCRYPTIONKEY` /
`XPACK_REPORTING_ENCRYPTIONKEY` — the generic name is **not** a Kibana
config key, and without the mapping the alerting APIs are disabled (P21).
Elasticsearch reports `yellow` because a single-node cluster cannot assign
replicas; this is expected and not a fault.

### 10.2 Bring-up

```bash
./scripts/elk-init.sh                              # render filebeat.yml, check .env
docker compose -f docker-compose.elk.yml up -d
./scripts/elk-init.sh                              # sync kibana_system + data views
```

The second init run changes the built-in `kibana_system` password to
`ELASTIC_PASSWORD` (Kibana refuses to start as `elastic`) and creates data views
`suricata-*` and `wazuh-elk-*`.

### 10.3 Verification commands

```bash
curl -s -u "elastic:$ELASTIC_PASSWORD" http://127.0.0.1:9201/_cat/indices?v
curl -s -u "elastic:$ELASTIC_PASSWORD" http://127.0.0.1:9201/suricata-*/_count
curl -s -u "elastic:$ELASTIC_PASSWORD" http://127.0.0.1:9201/wazuh-elk-*/_count
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:5602/api/status
docker compose -f docker-compose.elk.yml logs filebeat | tail -20
```

### 10.4 Result (verified)

All three services are up; ES health `yellow` (single node, expected) and Kibana
API returns 200/`available`. Heap caps: ES `heap_max_in_bytes = 1073741824`
(1024 MiB), Wazuh indexer `-Xms1024m -Xmx1024m` in the running JVM. Ports are
bound only to `192.168.29.129` and `127.0.0.1`; no `0.0.0.0`.

Filebeat ships both logs into daily indices with correct routing: `suricata-*`
1110 docs (`event.dataset: suricata.eve`), `wazuh-elk-*` 3244 docs
(`event.dataset: wazuh.alert`). Custom SIDs 900001–900003 are searchable in ES.
Kibana data views `suricata-*` and `wazuh-elk-*` use `@timestamp`.

Resource use: ES 1.7 GiB, Kibana 690 MiB, Filebeat 117 MiB; ~4.3 GiB free on the
host. No topology, IP, route or Wazuh-stack changes were made. Example passwords
left in `.env` by the template were rotated after this capture (P24); the old
value now returns HTTP 401 and `elk-init.sh` refuses placeholders.

Raw evidence: `docs/evidence/phase5-elk-checks.txt`,
`docs/evidence/phase5-elk.md`.

## 11. Phase 6 — Prometheus + Grafana (2026-11-26, verified)

### 11.1 Design

`docker-compose.monitoring.yml` is a third, separate compose project
(`hids-nids-monitoring`). Only Prometheus `9090` and Grafana `3000` are
published, on `192.168.29.129` and `127.0.0.1`. The three exporters stay on the
internal network.

| Job | Targets | Purpose |
|---|---|---|
| `prometheus` | self | scrape health |
| `node` | `node-exporter:9100` | Kali CPU/RAM/disk (host mounts) |
| `snmp` | R1 `192.168.29.20`, R2 `2.2.2.2`, R3 `3.3.3.3` | interface counters/status |
| `blackbox-tcp` | 8 lab service ports | TCP availability, no credentials |

SNMP community is rendered from `.env` into git-ignored
`monitoring/config/snmp.yml` by `scripts/monitoring-init.sh`. SNMPv2c is
already ACL-restricted to `192.168.29.129` (ACL 30, Phase 2).

### 11.2 Bring-up

```bash
./scripts/monitoring-init.sh
docker compose -f docker-compose.monitoring.yml up -d
```

Grafana provisions the Prometheus datasource and the 6-panel
`enit-lab-overview` dashboard from `monitoring/grafana/`. Admin credentials
come from `.env` (P24 rotated them away from the template defaults).

### 11.3 Verified result

Prometheus reports **13/13 targets up**: 8 TCP probes (Wazuh 443/9200/55000,
ES 9201, Kibana 5602, Prometheus 9090, Grafana 3000, R1 SSH 22), 3 SNMP
routers, node-exporter and Prometheus self. All `probe_success = 1`.
SNMP returns 17 interface series; Grafana health API is 200 and the dashboard
has 6 panels. Memory: Prometheus 35 MiB, Grafana 275 MiB, exporters <30 MiB
each; ~4.2 GiB still available.

R1's loopback `1.1.1.1` answers ping but not SNMP, so R1 is scraped at
`192.168.29.20` (P28 — cause not confirmed). These SNMP counters are aggregate;
OSPF/QoS evidence remains a GNS3 link-capture task.

Version-specific config fixes are recorded as P25 (Prometheus 3 retention
flag), P26 (snmp_exporter auth split), P27 (blackbox v0.29 TCP block).

Raw evidence: `docs/evidence/phase6-monitoring-checks.txt`,
`docs/evidence/phase6-monitoring.md`.

## 12. Phase 7 — Attack simulations (2026-11-26, verified)

### 12.1 Scope

Lab IPs only: R1 `192.168.29.20` and `192.168.56.2`, victim `192.168.56.21`,
plus the local `/home/lali/labtest` FIM folder. No other address, route,
adapter, firewall profile or router configuration was changed.

| Technique | Command | Target |
|---|---|---|
| ICMP sweep | `ping -c 12 -i 0.2` | R1 `192.168.29.20` |
| TCP SYN scan | `nmap -sS -F -n` | victim `.21`, R1 `.56.2` |
| XMAS scan | `nmap -sX -F -n` | victim `.21` |
| Failed logons (T1110) | `nxc winrm` ×5 as nonexistent `labghost` | victim `.21` |
| Discovery (T1033/T1087/T1082) | `whoami.exe`, `systeminfo.exe` | victim `.21` |
| FIM | file create + append | victim `.21`, Kali agent 001 |

### 12.2 NIDS results

Custom Suricata SIDs (definitions in `suricata/rules/local.rules`) went from
900001 ×5 / 900002 ×1 / 900003 ×1 to **900001 ×7 / 900002 ×2 / 900003 ×2**. The
same counts appear in `suricata-*` via Filebeat. A scoped tshark capture
(`docs/evidence/phase7-lab-scan.pcapng`, filter `host .21 or host .20 or host
.56.2`) contains only the three lab conversations; the saved file was
sanitised to remove SNMP packets, which expose the community string in
cleartext (P29). Suricata's live visibility remains limited to
Kali-sourced/destined/broadcast traffic.

### 12.3 HIDS results

Five 4625 events on the victim triggered Wazuh base rule 60122 (level 5), then
lab rule **100102** (level 12, `frequency: 5` / `timeframe: 120`). Discovery
binaries triggered **100100** (level 8), and file changes triggered **100101**
(level 10) on both FLARE-VM and Kali. All are indexed in `wazuh-elk-*`
(100100 = 123, 100101 = 10, 100102 = 1 at capture time). The nonexistent
`labghost` account avoided any lockout risk to `labadmin` (threshold 10).

### 12.4 Containment

Containment is **policy-based only**: FLARE-VM Adapter 1 is still VirtualBox
NAT (`10.0.2.15`, gateway `10.0.2.2`) and Adapter 2 is `192.168.56.21/24` with
blank gateway/DNS. The victim is **not internet-contained** — this must be
stated in the final report.

Raw evidence: `docs/evidence/phase7-attacks-checks.txt`,
`docs/evidence/phase7-attacks.md`, `docs/evidence/phase7-lab-scan.pcapng`.

### 12.5 Phase 11 extension — 14 more scenarios (2026-12-09)

`scripts/attacks-phase11.sh` reproduces the additional scenarios, with the same
hard target gate (R1 `192.168.29.20` / `192.168.56.2` and victim
`192.168.56.21` only) and cleanup of the Windows artefacts afterwards:

```bash
sudo -v
./scripts/attacks-phase11.sh
```

Network: ICMP sweep, XMAS, NULL, FIN, ACK, UDP and service scans against the
victim, SMB enumeration of the victim, SNMP default-community probe to R1, and
an SSH authentication burst against R1. Host: local account discovery,
scheduled-task creation, Run-key persistence and encoded PowerShell on the
victim. All **14/14 were detected** (SIDs 900001–900011; Wazuh 100103–100106).

Notes for the report:

- Scan rules use `flow:stateless` with `threshold:type both`; the ACK rule also
  requires `dsize:0; window:1024`. Each burst therefore emits one alert, and
  ambient ACK/data traffic no longer matches.
- `Local Security Policy → Other Object Access Events` must be enabled on the
  victim for 4698 (scheduled task) to reach the Wazuh agent.
- `LabTestTask`, the `Run\LabTest` value and `HKLM\SOFTWARE\LabTest` are removed
  after the run; verify leftovers before committing.
- Evidence window: `2026-12-09T15:57:25Z` → `15:58:38Z`; logs are written to
  `docs/evidence/phase11-attacks-*.log`.

Raw evidence: `docs/evidence/phase7-attacks.md` (Phase 11 section),
`scripts/attacks-phase11.sh`.

## 13. Phase 8 — QoS, rev 2 (2026-12-09, CLI-verified)

### 13.1 Dedicated QoS links

Per the professor's feedback, R1↔R2 and R2↔R3 now each have a second link that
carries the QoS traffic, built through an emulated switch:

| Link | Subnet | R1 side | peer side |
|---|---|---|---|
| R1 `Fa3/0` ↔ R2 `Fa1/0` via SW12 | `10.0.0.12/30` | `10.0.0.13` | R2 `10.0.0.14` |
| R2 `Fa2/0` ↔ R3 `Fa1/0` via SW23 | `10.0.0.16/30` | — | R2 `10.0.0.17`, R3 `10.0.0.18` |

The legacy triangle links keep `ip ospf cost 100`; the new links use the
default cost 1, so transit prefers them and falls back to the triangle. OSPF is
**10/10 adjacency entries FULL**. Switch cabling was confirmed with CDP:
R1 `Fa3/0`→SW12 `Fa1/0`, R2 `Fa1/0`→SW12 `Fa1/1`, R2 `Fa2/0`→SW23 `Fa1/0`,
R3 `Fa1/0`→SW23 `Fa1/1`, plus two SW12↔SW23 inter-switch links (deliberate L2
loop).

Configuration (from Kali, via `scripts/ios_cli.py`):

```bash
# R1
interface FastEthernet3/0
 description QOS-LINK-TO-R2
 ip address 10.0.0.13 255.255.255.252
 service-policy output PM-LAB-SHAPE-OUT
!
# R2 (both new links) and R3 Fa1/0 likewise, with 10.0.0.14 / .17 / .18
```

```bash
python3 scripts/ios_cli.py 192.168.29.20 scripts/ios/qos-R1.cmd --name R1 --ssh
python3 scripts/ios_cli.py 10.0.0.2      scripts/ios/qos-R2.cmd --name R2 --ssh
python3 scripts/ios_cli.py 10.0.0.6      scripts/ios/qos-R3.cmd --name R3 --ssh
```

### 13.2 Policy (multi-class)

Six ACLs classify voice (ICMP), video (80/443), signaling (DNS), critical
(SSH/RDP), bulk (FTP/5001). `PM-LAB-MARK-IN` marks EF/AF41/CS3/AF21 at the R1
edge and polices bulk at 5 Mbit/s (conform → AF11, exceed → drop).
`PM-LAB-QUEUE-OUT` provides LLQ for voice, CBWFQ for video/signaling/critical/
bulk (critical and bulk with WRED) and `fair-queue` for class-default.
`PM-LAB-SHAPE-OUT` wraps `PM-LAB-QUEUE-OUT` under `shape average 80000000` on
the new links. Pre-change configs: `~/lab-backups/R{1,2,3}-pre-qos-v2.cfg`
(mode 600, outside the repo). Rollback: `scripts/ios/qos-rollback-R{1,2,3}.cmd`.
The proposed ACL 121 was **not** applied.

### 13.3 Verified result

- OSPF **10/10 FULL** before and after the policy and after the failover test.
- R1 `Fa3/0`: `shape (average) cir 80000000, bc 320000, be 320000`, child
  policy attached.
- Per-class packets on R1 `Fa3/0` after one burst per class: voice **106**,
  video **200**, signaling **200**, critical **2134** (includes the SSH
  session), bulk **200**; bulk policer **200 conformed / 0 exceeded**;
  priority-class drops **0**.
- Cable-cut simulation (both ends of R1–R2 QoS link shut in parallel for ~10 s):
  **120/150 pings received (20% loss)**, single **6.36 s** gap, then traffic
  resumed over the legacy triangle; 0% loss after recovery.
- One-sided shutdown produced 43.75% loss — expected OSPF asymmetry (the far
  end keeps the adjacency until the 40 s dead timer), so the documented test
  shuts both ends.

### 13.4 Switch limitation — PVST+ only

The Dynamips `NM-16ESW` module implements **802.1D PVST+ only** and has no
`spanning-tree mode` command, so RSTP/Rapid-PVST cannot be enabled. PVST+
root/blocked-port behaviour protects the two-link loop. On real Catalyst
hardware the equivalent is `spanning-tree mode rapid-pvst`; true RSTP needs
Cisco IOU L2 (GNS3 VM) or another L2 platform.

SW12/SW23 have no management IP and the GNS3 consoles are not reachable from
Kali. To capture the spanning-tree evidence, open the switch console in GNS3 on
the Windows host and run:

```
enable
show interfaces status
show spanning-tree vlan 1
show spanning-tree root
show cdp neighbors
```

Expected: four router-facing ports `connected` in VLAN 1, one root bridge, and
one of the two inter-switch links in `BLK`/`Altn` state. Paste the output into
`docs/evidence/phase8-qos.md`.

### 13.5 Limitation — GNS3 link capture

Packet-level proof on the router-to-router links would have to be captured on
the Windows GNS3 host, which is not reachable from Kali. The phase is closed on
the IOS counters, ping failover and Kali-side DSCP evidence; the GNS3 capture
remains a **documented limitation**, not a failed check. Do not substitute
Suricata's live capture.

Raw evidence: `docs/evidence/phase8-qos-checks.txt`,
`docs/evidence/phase8-qos.md`.

## 14. Phase 9 — Alerting and demo (2026-11-26, verified)

### 14.1 Alerting

No SMTP host, recipient or webhook is configured in `.env`, so alerting uses a
self-contained Kibana `.server-log` connector (`lab-server-log`) and two
`.es-query` rules from `alerting/rules/`:

- `Lab - Wazuh T1110 (rule 100102)` — `wazuh-elk-*`, >0 in 10 m;
- `Lab - Suricata custom SIDs (900001-3)` — `suricata-*`, >0 in 10 m.

Both run every minute with action group `query matched` and
`notify_when: onActiveAlert`. `scripts/alerting-init.sh` is idempotent.

```bash
./scripts/alerting-init.sh
```

Verified: both rules enabled, two alert documents in
`.internal.alerts-stack-*`, and `LAB ALERT:` lines in the Kibana container log.
No external email or webhook delivery is claimed (P30).

### 14.2 Dashboard and demo

The Grafana overview has a seventh panel, `Lab scope and limitations`, with
the IP plan, visibility/containment caveats and expected yellow ES health.

`scripts/demo.sh` runs a ~10-minute lab-only sequence (health → recon → failed
logons → FIM/discovery → alert provisioning → verification) with a hard target
safety gate and no password in its output. The recorded run
`docs/evidence/demo-20261126T215811Z.log` shows all checks green, Suricata SIDs
19→22, Wazuh 100101 = 12 / 100102 = 3, two Kibana alert documents, server-log
actions and Grafana HTTP 200.

Raw evidence: `docs/evidence/phase9-alerting-demo.md`,
`docs/evidence/demo-*.log`.

## 15. Phase 10 — Final documentation (2026-11-28)

No lab configuration was changed in this phase. The final deliverables were
assembled from the recorded evidence:

- `docs/architecture.md` — Mermaid topology and telemetry diagrams, port
  bindings and repository map.
- `docs/final-report.md` — requirements traceability, KPI table with formulas
  and data sources, verified facts vs assumptions, limitations, evidence index
  and fast reproduction path.
- `docs/report-notes.md` — narrative outline matching the course report
  structure (introduction → presentation → cahier des charges → realization →
  conclusion → bibliography/annexes), including the mandatory caveats.

Before handing in, re-run `./scripts/check-lab.sh` and the secret scan; do not
copy `.env`, certificates, real router configs or unsanitised captures into the
report.

## 16. Visual demo for a live presentation

Run this from the Kali **desktop** session (`DISPLAY` set), not over plain SSH:

```bash
./scripts/demo-visual.sh
```

The script:

1. ensures the Wazuh, ELK and monitoring compose projects are up;
2. starts Suricata;
3. provisions the two Kibana alert rules with `./scripts/alerting-init.sh`;
4. waits for the Wazuh dashboard, Kibana, Grafana and Prometheus APIs;
5. opens these tabs:

| Tab | Purpose |
|---|---|
| `https://192.168.29.129/` | Wazuh agents, rule 100102, FIM events |
| `http://127.0.0.1:5602/` | Kibana Discover on `suricata-*` / `wazuh-elk-*` and Alerting rules |
| `http://127.0.0.1:3000/d/enit-lab-overview` | Grafana 7-panel overview |
| `http://127.0.0.1:9090/targets` | Prometheus 13/13 targets |

Logins are read from the git-ignored `.env`: `admin` / `WAZUH_INDEXER_PASSWORD`
for Wazuh, `elastic` / `ELASTIC_PASSWORD` for Kibana, and
`GRAFANA_ADMIN_USER` / `GRAFANA_ADMIN_PASSWORD` for Grafana. Prometheus needs
no login. The Wazuh dashboard uses a self-signed certificate — accept the
warning. Never paste credential values into the repository, README or docs.

In a second terminal, run `./scripts/demo.sh` to generate lab-only events and
print before/after detection counts while the dashboards are open. For a live
alert feed:

```bash
sudo -n tail -f /var/log/suricata/eve.json \
  | jq -c 'select(.event_type=="alert") | {time:.timestamp,src:.src_ip,dst:.dest_ip,sid:.alert.signature_id,sig:.alert.signature}'

sudo -n docker exec hids-nids-lab-wazuh.manager-1 \
  tail -f /var/ossec/logs/alerts/alerts.json \
  | jq -c 'select(.rule.level >= 8) | {time:.timestamp,rule:.rule.id,level:.rule.level,agent:.agent.name,desc:.rule.description}'
```
