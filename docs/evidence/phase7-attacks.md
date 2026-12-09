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

## Phase 11 extension — additional attack scenarios (2026-12-09)

Per the professor's feedback, ten more network scenarios and four more
host-side scenarios were executed. All were confined to R1 `192.168.29.20`
and the victim `192.168.56.21`. **All 14/14 produced at least one lab alert,
which brings the lab total to 21/21 detected scenarios (7 in Phase 7).**

The clean evidence window is `2026-12-09T15:57:25Z` → `15:58:38Z` (one run of
`scripts/attacks-phase11.sh`). Counts below are alerts in that window; some
rules intentionally emit two alerts for one run (e.g. `net.exe` plus the
`net1.exe` child, or two SMB sessions).

### Network scenarios (Suricata)

| Scenario | Tool / target | Rule | Alerts in window |
|---|---|---|---|
| ICMP sweep | `ping -c 12 -i 0.2` → `.21` | 900003 | 1 |
| XMAS scan | `nmap -sX -F` → `.21` | 900002 | 1 |
| NULL scan | `nmap -sN -F` → `.21` | 900005 | 1 |
| FIN scan | `nmap -sF -F` → `.21` | 900006 | 1 |
| ACK scan | `nmap -sA -F` → `.21` | 900007 | 1 |
| UDP scan | `nmap -sU` (25 ports) → `.21` | 900004 | 1 |
| Service/version scan | `nmap -sV -F` → `.21` | 900001 (SYN sweep) | 1 |
| SMB enumeration | `smbclient -L //.21 -N` | 900009 | 2 |
| SNMP wrong community | `snmpwalk -v2c -c public` → R1 `.20` | 900010 | 1 |
| SSH auth burst | `nmap ssh-brute` (13 guesses) → R1 `.20` | 900011 | 2 |

### Host scenarios (Wazuh, FLARE-VM agent 003)

| Scenario | Lab command | Rule | Alerts in window |
|---|---|---|---|
| Local account discovery | `net user` / `net localgroup administrators` | 100106 (Sysmon 61603 + command line) | 2 (`net.exe`, `net1.exe`) |
| Scheduled-task creation | `schtasks /create /tn LabTestTask …` | 100103 (Security 4698 → base 60228) | 1 |
| Registry Run-key persistence | `reg add HKLM\…\CurrentVersion\Run /v LabTest …` | 100104 (Sysmon 13; base 92300) | 1 |
| Encoded PowerShell | `powershell -NoProfile -EncodedCommand <base64>` | 100105 (Sysmon 61603 + `-enc`) | 1 |

`Local Security Policy → Other Object Access Events` was enabled on the victim
so that event 4698 is written to the Security channel. The registry test used
the standard `Run` key because Sysmon's active configuration does not include
an arbitrary `HKLM\SOFTWARE\LabTest` path; the value pointed to a non-existent
file. The `Run\LabTest` value, the `LabTestTask` task and the temporary
`HKLM\SOFTWARE\LabTest` key were deleted after the run.

### Detection tuning note

The first ACK-scan rule (`flags:A`) produced 38 alerts on ordinary ACK/data
traffic, and a later `flow:stateless` draft still matched data-bearing ACKs
from internet hosts. The final rule is:

```
flags:A; flow:stateless; dsize:0; window:1024;
threshold:type both, track by_src, count 10, seconds 10;
```

Nmap ACK-scan probes are empty (`dsize:0`), advertise window 1024, and create
no tracked flow. The final scan rules were validated offline with `suricata -r`
against the captured pcaps before being deployed; each now emits exactly one
alert per burst. The same `both` threshold style is used for the SYN, ICMP, UDP,
NULL, FIN and SSH rules.

### Reproduction

```bash
sudo -v
./scripts/attacks-phase11.sh        # writes docs/evidence/phase11-attacks-*.log
```

## Related files

- `docs/evidence/phase7-attacks-checks.txt` (raw command output, Phase 7)
- `docs/evidence/phase7-lab-scan.pcapng` (scoped packet capture)
- `docs/evidence/phase11-attacks-*.log` (Phase 11 console + ES counts)
- `scripts/attacks-phase11.sh` (reproducible, hard target gate)
- `suricata/rules/local.rules` (SIDs 900001–900011)
- `wazuh/config/wazuh_cluster/local_rules.xml` (rules 100100–100106)
- `docs/runbook.md` §12
