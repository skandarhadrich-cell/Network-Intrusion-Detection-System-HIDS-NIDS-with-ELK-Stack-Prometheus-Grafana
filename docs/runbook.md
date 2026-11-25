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
| Elasticsearch | _pending (1–2 GB)_ | `docker-compose.yml` / `jvm.options` |
| Wazuh indexer | _pending (1–2 GB)_ | `wazuh/config/wazuh_indexer_jvm.options` |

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

```bash
# transient route to the router interlinks (does NOT edit the NM profile)
sudo ip route add 10.0.0.0/24 via 192.168.29.20 dev eth0

# lab-only reachability — never .1, .2 or .254
ping -c3 192.168.29.20
ping -c3 192.168.29.21
ping -c3 1.1.1.1          # R1 loopback, once OSPF/static is up
traceroute -n 192.168.29.21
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

