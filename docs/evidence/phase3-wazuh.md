# Phase 3 evidence — Wazuh single-node stack

**Date:** 2026-11-26 (UTC) · **Host:** Kali `192.168.29.129` · **Stack:** Wazuh 4.13.0

Raw command output: [`phase3-wazuh-checks.txt`](phase3-wazuh-checks.txt).

## 1. What is running

| Container | Image | State | Published |
|---|---|---|---|
| `hids-nids-lab-wazuh.manager-1` | `wazuh/wazuh-manager:4.13.0` | Up | `192.168.29.129:1514-1515`, `:514/udp`, `:55000`; `127.0.0.1:55000` |
| `hids-nids-lab-wazuh.indexer-1` | `wazuh/wazuh-indexer:4.13.0` | Up | `192.168.29.129:9200`; `127.0.0.1:9200` |
| `hids-nids-lab-wazuh.dashboard-1` | `wazuh/wazuh-dashboard:4.13.0` | Up | `192.168.29.129:443`; `127.0.0.1:443` |

No port is bound to `0.0.0.0`, so the stack is not exposed to the physical LAN.

## 2. Service health

| Check | Result |
|---|---|
| `GET /_cluster/health` (authenticated) | `status: green`, 1 node, 19 active shards, 0 unassigned |
| Wazuh API `POST /security/user/authenticate` | HTTP **200**, JWT returned |
| Dashboard `/app/login` | HTTP **200** |
| Manager daemons | `analysisd`, `remoted`, `syscheckd`, `logcollector`, `modulesd`, `db`, `execd`, `authd`, `monitord`, `apid` running; `clusterd`/`maild` intentionally off (single node, no SMTP yet) |
| `wazuh-analysisd -t` | exit 0, no config errors |
| Filebeat | connected to the indexer over TLS, shipping alerts |

## 3. Heap / memory budget

| Item | Value |
|---|---|
| Indexer heap (from the running JVM) | `-Xms1024m -Xmx1024m` |
| `WAZUH_INDEXER_HEAP_MB` in `.env` | `1024` (within the 1–2 GB cap) |
| Indexer RSS | 1.698 GiB |
| Manager RSS | 0.539 GiB |
| Dashboard RSS | 0.188 GiB |
| Host RAM after start | 4.5 GiB used, 6.9 GiB available of 11.37 GiB |

## 4. Agents

```
ID: 000, Name: wazuh.manager (server), IP: 127.0.0.1, Active/Local
ID: 001, Name: Lali, IP: any, Active
ID: 003, Name: FLARE-VM, IP: any, Active
```

| Agent | Version | Group | FIM | Notes |
|---|---|---|---|---|
| 001 `Lali` | 4.13.0-1 (apt, pinned + held) | `default` | realtime `/home/lali/labtest` | enrolled via `Valid key received`, connected to `[192.168.29.129]:1514/tcp` |
| 003 `FLARE-VM` | 4.13.0 (MSI) | `windows` | realtime `c:\users\public\labtest` + `hosts` | Win10 Home, Sysmon64 running, enrolled after clearing a stale key (P18) |

Management access: dedicated local admin `labadmin` (password in `.env`,
never committed); WinRM `5985` NTLM works from Kali. The one-shot bootstrap
server was stopped and the rendered script deleted. Raw output:
[`phase3-wazuh-windows.txt`](phase3-wazuh-windows.txt).

## 5. Custom rules (loaded and proven)

| ID | Level | Meaning |
|---|---|---|
| 100100 | 8 | Sysmon process-creation discovery tools (T1033/T1087/T1082) |
| 100101 | 10 | FIM change/add under `labtest` |
| 100102 | 12 | 5 × Windows 4625 in 120 s (T1110) |

Live proof for 100101 (from `alerts.json`, also indexed in
`wazuh-alerts-*`):

Linux agent 001:

```
2026-11-26T02:58:36.612+0000 rule 100101 level 10
  /home/lali/labtest/fim-test.txt   modified  md5 0076240e
2026-11-26T02:58:41.611+0000 rule 100101 level 10
  /home/lali/labtest/new-file-*.txt added     md5 d41d8cd9
```

Windows agent 003 (group `windows` config applied):

```
2026-11-26T03:23:38.437+0000 rule 100101 level 10 agent FLARE-VM
  c:\users\public\labtest\win-fim-003.txt | added
2026-11-26T03:23:40.519+0000 rule 100101 level 10 agent FLARE-VM
  c:\users\public\labtest\win-fim-003.txt | modified
```

Rule 100100 also fired on Windows from Sysmon event 1 for `whoami.exe` and
`systeminfo.exe` (level 8, agent `FLARE-VM`). Rule 100102 is loaded and awaits a
logon-failure scenario in Phase 7.

## 6. Operational notes

- `scripts/wazuh-init.sh` renders the bcrypt user database, the dashboard API
  credential file and the TLS material from `.env`; all outputs are git-ignored.
- `scripts/wazuh-post-up.sh` repairs the `shared/windows` ownership after any
  container recreation (see P14).
- `scripts/check-lab.sh` now verifies the three containers, indexer health and
  active agents.
- Deviations/troubleshooting recorded as P12 (agent version skew), P13 (API
  password policy), P14 (merged.mg permissions / rootcheck databases), P15
  (loopback publishing), P16 (realtime FIM watch), P17 (UDP 514 conflict),
  P18 (stale Windows agent config/key), P19 (`<groups>` placement).
- The Windows agent is named `FLARE-VM` (ID 003); the Windows hostname is `PFA`.
  The stale duplicate `002 PFA` was removed from the manager.
