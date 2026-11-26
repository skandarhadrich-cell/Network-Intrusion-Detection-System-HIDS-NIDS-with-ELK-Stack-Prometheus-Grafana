# Phase 8 — QoS (applied and CLI-verified 2026-11-26)

**Closure decision (user, 2026-11-26):** Phase 8 is closed on the IOS counter
and Kali-side packet evidence below. The GNS3 link capture was not performed
and is carried forward as a documented limitation, not as a failed check.

## Policy

The same policy is defined on all three routers; it is QoS-only and does not
touch addressing, OSPF, ACL 20/30/120 or any default route. The proposed
`access-list 121` was **not** applied.

| Object | Definition |
|---|---|
| `ACL-LAB-ICMP` | `permit icmp any any` |
| `class-map CM-LAB-ICMP` | `match access-group name ACL-LAB-ICMP` |
| `policy-map PM-LAB-MARK-IN` | `set dscp ef` (DSCP 46) |
| `policy-map PM-LAB-QUEUE-OUT` | `priority percent 10` for the class, `fair-queue` for `class-default` |

Input marking is applied to R1 `Fa1/0`, `Fa0/0`, `Fa0/1` and R2/R3 `Fa0/0`,
`Fa0/1`. Output LLQ is applied to the four router-to-router FastEthernet
interfaces (R1 `Fa0/0`/`Fa0/1`, R2 `Fa0/0`/`Fa0/1`, R3 `Fa0/0`/`Fa0/1`).
Files: `scripts/ios/qos-R{1,2,3}.cmd`; rollback files
`scripts/ios/qos-rollback-R{1,2,3}.cmd`. Pre-change `show running-config`
snapshots are in `~/lab-backups/R{1,2,3}-pre-qos.cfg` (mode 600, outside the
repo, so no secrets are committed).

## Verified from the router CLI

- OSPF remains **6/6 FULL** on all three routers after configuration and after
  the load test.
- R1 `Fa0/0`: input policy marked **462 packets** EF; output priority class
  sent **466 packets**, queue depth 0, `b/w exceed drops: 0`.
- R2 `Fa0/0` input policy marked **465 packets** EF; output priority class had
  0 drops. R3 `Fa0/1` marked 43 packets EF; all queues show 0 drops.
- R1 self, R2/R3 loopbacks replied to all pings (**0% loss**).

## Verified on the wire from Kali

A tshark capture on `eth0` during pings to R2 loopback `2.2.2.2` showed:

```
12 x 2.2.2.2 -> 192.168.29.129   DSCP 46 (EF)   <- marked by R2 ingress policy
12 x 192.168.29.129 -> 2.2.2.2   DSCP 0         <- before R1 ingress marking
```

This is packet-level proof that DSCP marking and preservation work across a
router hop. It does **not** prove what happens on the R1↔R2 / R1↔R3 links
themselves — that requires a GNS3 link capture.

## Delay, jitter and loss (lab endpoints)

| Condition | min / avg / max / mdev RTT (ms) | Loss |
|---|---|---|
| Baseline, 30 pings to `2.2.2.2` | 16.6 / 27.7 / 40.1 / 4.5 | 0% |
| Transient `tc netem delay 30ms` on Kali egress | 42.0 / 56.2 / 63.0 / 4.4 | 0% |
| Restored `fq_codel` | 13.2 / 21.8 / 31.2 / 5.4 | 0% |
| Load: 300 ICMP packets at 5 ms interval | 20.2 / 30.7 / 41.8 / **2.3** | 0% |

The netem qdisc was removed immediately after the test; `tc qdisc show dev
eth0` reports `fq_codel` again. Under load the priority class delivered 465
packets with **0 drops** and jitter (mdev) fell to 2.3 ms.

## GNS3 capture — not performed (documented limitation)

GNS3 runs on the Windows host and is not reachable from Kali (no GNS3 server
on the lab LAN, no shared project folder mounted). These steps must be run
there to complete the router-to-router evidence required by the brief:

1. In GNS3, start a Wireshark capture on the **R1 Fa0/0 ↔ R2 Fa0/0** link.
2. From Kali run: `ping -c 20 -i 0.1 2.2.2.2`.
3. Stop the capture and apply display filter `icmp && ip.dsfield.dscp == 46`.
   Echo requests leaving R1 should carry DSCP 46; save the capture as
   `docs/evidence/phase8-gns3-r1-r2.pcapng`.
4. Optional OSPF convergence measurement: capture the same link, then pause
   that link in GNS3, time `show ip ospf neighbor` until adjacency drops,
   resume it, and time until it returns to FULL. Restore the link immediately.

Do not use Suricata's live capture for this — it only sees Kali-sourced,
Kali-destined and broadcast traffic. No GNS3 capture or link failure was
performed by the agent.

## Scope and containment

No NAT, default route, IP address, VM adapter or Windows firewall setting was
changed. Kali `eth0` is still `192.168.29.129/24` with default gateway
`192.168.29.2`; lab routes are unchanged. R1's loopback `1.1.1.1` answers ping
but times out for SSH and SNMP, so R1 management uses `192.168.29.20` (P28).

## Related files

- `docs/evidence/phase8-qos-checks.txt` (raw CLI/capture/measurement output)
- `scripts/ios/qos-R{1,2,3}.cmd`, `scripts/ios/qos-rollback-R{1,2,3}.cmd`
- `docs/runbook.md` §13
