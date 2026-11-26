# Phase 4 — Suricata NIDS (verified 2026-11-26)

## Installed software

| Component | Version | Source |
|---|---|---|
| suricata | 1:8.0.8-1 RELEASE | Kali apt |
| suricata-update | 1.3.8 | Kali apt |
| ET Open rules | 53,603 alert rules | `sudo suricata-update` (Kali NAT) |

`suricata.service` is **active** and **enabled**. No topology, IP, route or
firewall changes were made; rule download used the existing Kali NAT path.

## Configuration (from `suricata --dump-config`)

```
vars.address-groups.HOME_NET = [192.168.29.0/24,192.168.56.0/24,10.0.0.0/24,1.1.1.1/32,2.2.2.2/32,3.3.3.3/32]
vars.address-groups.EXTERNAL_NET = any
af-packet.0.interface = eth0
```

Kernel confirms `promiscuity 8` on `eth0`. Original YAML saved as
`/etc/suricata/suricata.yaml.labbak`; `scripts/suricata-deploy.sh` reapplies the
lab settings and installs `suricata/rules/local.rules` idempotently, validating
with `suricata -T` before starting the service.

| SID | Level / class | Rule |
|---|---|---|
| 900001 | attempted-recon | TCP SYN sweep — 20 SYNs / 10 s, track `by_src` |
| 900002 | attempted-recon | XMAS flags (`FPU,12`), rate-limited 1 / 60 s |
| 900003 | attempted-recon | ICMP echo sweep (`itype:8`) — 10 / 10 s |

## Live verification (targets: R1 `.20`, victim `.56.21` only)

```
ping -c 12 -i 0.2 192.168.29.20
sudo nmap -sS -F -n 192.168.56.21
sudo nmap -sX -F -n 192.168.56.21
```

Latest startup: `53607 rules successfully loaded, 0 rules failed, 0 rules
skipped` (the first test run had one failed local rule — see P20).

EVE JSON alerts observed (`/var/log/suricata/eve.json`, 23 total):

```
900001 x5  LAB NIDS TCP SYN sweep (20/10s)     192.168.29.129 -> 192.168.56.21
900002 x1  LAB NIDS TCP XMAS scan flags        192.168.29.129 -> 192.168.56.21
900003 x1  LAB NIDS ICMP echo sweep (10/10s)   192.168.29.129 -> 192.168.29.20
2100366 x12 GPL ICMP PING *NIX
2010935/2010937/2010939 x1  ET SCAN suspicious inbound to MSSQL/MySQL/PostgreSQL
```

All custom rules fired from lab-only traffic. Memory: Suricata RSS ≈ 488 MB
(~476 MiB); ~6.4 GiB still available on the host. `eth0` remains
`192.168.29.129/24` with default via `192.168.29.2`.

## Visibility boundary (must appear in the final report)

Promiscuous mode works, but the vNIC only delivers frames sourced from Kali,
destined to Kali, or broadcast. **Router-to-router traffic is not visible to
Suricata on `eth0`.** OSPF neighbour/reconvergence and QoS evidence must come
from GNS3 link captures (Phase 8), not from this live capture.

## Related files

- `suricata/rules/local.rules`
- `scripts/suricata-deploy.sh`
- `docs/evidence/phase4-suricata-checks.txt` (raw command output)
- `docs/problems.md` P20 (ICMP `itype` syntax on Suricata 8)
