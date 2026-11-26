# Phase 7 — Attack simulations (verified 2026-11-26)

All activity was confined to lab addresses. No real LAN, internet address,
`.1`/`.2`/`.254`/`.56.1`/`.56.100` host, adapter, route, firewall profile or
router configuration was touched.

## Scope and targets

| Scenario | Tool | Target | Purpose |
|---|---|---|---|
| ICMP sweep | `ping -c 12 -i 0.2` | R1 `192.168.29.20` | NIDS ICMP sweep (900003) |
| SYN scan | `nmap -sS -F -n` | victim `192.168.56.21` | NIDS TCP SYN sweep (900001) |
| XMAS scan | `nmap -sX -F -n` | victim `192.168.56.21` | NIDS XMAS flags (900002) |
| SYN scan | `nmap -sS -F -n` | R1 host-only `192.168.56.2` | NIDS on the victim-side segment |
| Failed logons | `nxc winrm` ×5, user `labghost` | victim `192.168.56.21` | Wazuh T1110 rule 100102 |
| FIM + discovery | PowerShell `Set-Content`/`Add-Content`, `whoami.exe`, `systeminfo.exe` | victim `C:\Users\Public\labtest\` | Wazuh rules 100101, 100100 |
| Linux FIM | shell `printf` | Kali `/home/lali/labtest/` | Wazuh rule 100101 (agent 001) |

`labghost` is a nonexistent account, so the lockout threshold (10) was never
at risk for `labadmin`. Windows Security log showed exactly 5 × event 4625 in
the following 2 hours.

## NIDS results (Suricata → Elasticsearch)

Custom SID counts before → after recon:

| SID | Before | After | In ES |
|---|---|---|---|
| 900001 (TCP SYN sweep) | 5 | 7 | 7 |
| 900002 (XMAS flags) | 1 | 2 | 2 |
| 900003 (ICMP echo sweep) | 1 | 2 | 2 |

The full EVE feed is shipped by Filebeat to `suricata-2026.11.26`, so the ES
counts match the host-side counts.

## HIDS results (Wazuh → Elasticsearch)

| Rule | Level | Agent | Evidence |
|---|---|---|---|
| 60122 (base) | 5 | FLARE-VM | 5 × "Logon Failure - Unknown user or bad password" at 21:31:03–21:31:18 |
| 100102 (lab) | 12 | FLARE-VM | "Lab T1110: repeated Windows logon failures (5 in 120 s)" at 21:31:23 |
| 100101 (lab) | 10 | FLARE-VM | FIM on `c:\users\public\labtest\attack-sim.txt` at 21:32:10/12 |
| 100100 (lab) | 8 | FLARE-VM | Discovery binaries (`whoami.exe`, `systeminfo.exe`) at 21:32:13 |
| 100101 (lab) | 10 | Lali | FIM on `/home/lali/labtest/attack-sim.txt` at 21:32:15/17 |

ES indexed counts at capture time: 100100 = 123, 100101 = 10, 100102 = 1.
Rule 100102 is a correlation rule (`frequency: 5`, `timeframe: 120`), so one
alert for the burst is the expected outcome.

## Packet capture

`docs/evidence/phase7-lab-scan.pcapng` (99 KiB, tshark on `eth0`, capture
filter restricted to the three lab hosts). SNMP packets were removed from the
saved capture because SNMPv2c carries the community string in cleartext (P29);
the raw command output still records the original counts. IPv4 conversations
in the sanitized capture:

```
192.168.56.21  <-> 192.168.29.129   536 frames / 54 kB
192.168.29.129 <-> 192.168.56.2     269 frames / 15 kB
192.168.29.129 <-> 192.168.29.20     31 frames / 2.8 kB
```

Only lab IPs are present. Suricata's view remains limited to traffic sourced
from, destined to, or broadcast to Kali (promiscuous mode is enabled, but the
virtual switch does not mirror victim↔router traffic); router-to-router
evidence must come from GNS3 link captures. This capture is a local sanity
check, not a substitute for those.

## Containment

Containment is **policy-based only**. FLARE-VM Adapter 1 remains VirtualBox
NAT (`10.0.2.15`, gateway `10.0.2.2`) from Phase 1b, and Adapter 2 remains
`192.168.56.21/24` with blank gateway/DNS. The victim is therefore **not
internet-contained**; this limitation is stated in the final report. No NAT,
routes, adapters, firewall profiles or router configuration were changed in
this phase. Kali `eth0` stayed `192.168.29.129/24` with default gateway
`192.168.29.2`.

## Related files

- `docs/evidence/phase7-attacks-checks.txt` (raw command output)
- `docs/evidence/phase7-lab-scan.pcapng` (scoped packet capture)
- `wazuh/config/wazuh_cluster/local_rules.xml` (rules 100100–100102)
- `docs/runbook.md` §12
