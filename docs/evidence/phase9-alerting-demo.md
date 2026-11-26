# Phase 9 — Alerting and demo (verified 2026-11-26)

## Alerting design

`SMTP_HOST`, `SMTP_USER`, `SMTP_PASSWORD`, `ALERT_TO` and `WEBHOOK_URL` are
**empty** in `.env`, so no external email or webhook destination exists in this
lab. Rather than invent a destination, alerting is self-contained in Kibana:

| Object | Value |
|---|---|
| Connector | `lab-server-log` (`.server-log`, no config/secret) |
| Rule 1 | `Lab - Wazuh T1110 (rule 100102)` — `.es-query` on `wazuh-elk-*`, `rule.id:100102`, >0 in 10 m |
| Rule 2 | `Lab - Suricata custom SIDs (900001-3)` — `.es-query` on `suricata-*`, SIDs 900001/2/3, >0 in 10 m |
| Schedule | every 1 minute; action group `query matched`, `notify_when: onActiveAlert` |

`scripts/alerting-init.sh` creates or updates these from `alerting/rules/*.json`
and is idempotent. The action writes a line to the Kibana container log and
Kibana stores an alert document in `.internal.alerts-stack-*`.

**Verified**: both rules enabled; two alert documents with
`kibana.alert.rule.uuid`; server-log lines such as
`LAB ALERT: Wazuh rule 100102 ... — 2 hits in 10m` and
`LAB ALERT: Suricata custom NIDS SID fired — 9 hits`. Email/webhook delivery
is **not** claimed — no destination was configured (P30).

## Dashboard cleanup

`monitoring/grafana/dashboards/lab-overview.json` now has 7 panels: the
original six plus a markdown panel `Lab scope and limitations` recording the
lab IP plan, the R1 loopback management caveat, Suricata's visibility limit,
the GNS3-capture requirement for router-to-router evidence, the
policy-only containment statement and the expected yellow ES health.
Grafana's file provisioner picked it up (verified via the API: 7 panels).

## Demo

`scripts/demo.sh` is an approximately 10-minute, lab-IP-only run-through with
a hard safety gate that refuses targets outside `192.168.56.21` /
`192.168.29.20` / `192.168.56.2`. It reads the Windows password from `.env`
and never prints it; output is teed to a timestamped log.

Run `2026-11-26T21:58:11Z` (`docs/evidence/demo-20261126T215811Z.log`):

| T+ | Step | Result |
|---|---|---|
| 0 | Health baseline | all `check-lab.sh` checks green |
| 1 | Pre-attack counts | Suricata SIDs 19, Wazuh lab rules 135 |
| 2 | ICMP sweep + SYN/XMAS scans | lab IPs only |
| 3 | 5 failed logons as `labghost` | nonexistent user, no lockout risk |
| 4 | FIM files + discovery commands | victim and Kali agent |
| 5 | `alerting-init.sh` | connector + 2 rules idempotent |
| 6 | 90 s analysis/ship/evaluate | — |
| 7 | Verify | Suricata SIDs 22, Wazuh 100102 = 3, 100101 = 12, Kibana alert docs = 2, server-log lines present, Grafana HTTP 200 |

The stale `WIN_VICTIM_IP=192.168.29.21` in the git-ignored `.env` was corrected
to `192.168.56.21`; the demo's safety gate caught the bad value before any
traffic was sent (P31).

## Scope statement

Containment remains **policy-based only**: FLARE-VM Adapter 1 is still
VirtualBox NAT, so the victim is **not internet-contained**. No topology, IP,
route, adapter or firewall change was made in this phase.

## Related files

- `scripts/alerting-init.sh`, `alerting/rules/*.json`
- `scripts/demo.sh`, `docs/evidence/demo-20261126T215811Z.log`
- `monitoring/grafana/dashboards/lab-overview.json`
- `docs/runbook.md` §14, `docs/problems.md` P30–P31
