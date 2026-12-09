# Phase 8 — QoS (rev 2, applied and CLI-verified 2026-12-09)

**Closure note.** The original Phase 8 (single-class ICMP→EF marking) was
closed on 2026-11-26 on IOS counters and a Kali-side DSCP capture. Rev 2,
requested by the professor, adds two dedicated QoS links (SW12, SW23) and a
multi-class mark/queue/shape policy. It is still QoS-only: addressing, routing,
ACL 20/30/120 and the "no default route / no NAT" rules are unchanged.

## Dedicated QoS links

| Link | Subnet | R1 side | peer side |
|---|---|---|---|
| R1 `Fa3/0` ↔ R2 `Fa1/0` (via SW12) | `10.0.0.12/30` | `10.0.0.13` | R2 `10.0.0.14` |
| R2 `Fa2/0` ↔ R3 `Fa1/0` (via SW23) | `10.0.0.16/30` | — | R2 `10.0.0.17`, R3 `10.0.0.18` |

The legacy triangle links keep `ip ospf cost 100`; the new links use the
default cost 1. Transit therefore prefers the QoS links and falls back to the
triangle if they fail. After cutover OSPF shows **10/10 FULL adjacency
entries** across five links (R1 3, R2 4, R3 3).

SW12/SW23 are c3725 + `NM-16ESW` switches (`12.4(15)T14 ADVENTERPRISEK9-M`).
CDP confirms: R1 `Fa3/0`→SW12 `Fa1/0`, R2 `Fa1/0`→SW12 `Fa1/1`, R2
`Fa2/0`→SW23 `Fa1/0`, R3 `Fa1/0`→SW23 `Fa1/1`, plus the two SW12↔SW23 links.
The two inter-switch links form a deliberate L2 loop.

**Spanning-tree limitation (important for the report).** The Dynamips
`NM-16ESW` implements **802.1D PVST+ only**. It has no `spanning-tree mode`
command, so RSTP/Rapid-PVST cannot be enabled on this emulated switch.
PVST+ root/blocked-port behaviour is used in the lab; on real Catalyst
hardware the equivalent configuration is `spanning-tree mode rapid-pvst`.
True RSTP would require Cisco IOU L2 (GNS3 VM) or another L2 platform.

## Policy (same objects on R1/R2/R3)

| Object | Definition |
|---|---|
| `ACL-LAB-VOICE` | `permit icmp any any` |
| `ACL-LAB-VIDEO` | `tcp any any eq 80`, `eq 443` |
| `ACL-LAB-SIGNALING` | `udp/tcp any any eq 53` |
| `ACL-LAB-CRITICAL` | `tcp any any eq 22`, `eq 3389` |
| `ACL-LAB-BULK` | `tcp any any eq 20`, `eq 21`, `eq 5001` |
| `CM-LAB-MARK-*` | match the ACLs above (edge classification) |
| `CM-LAB-VOICE/VIDEO/SIGNALING/CRITICAL/BULK` | match DSCP `ef` / `af41` / `cs3` / `af21` / `af11` (transit trust) |
| `PM-LAB-MARK-IN` | `set dscp ef/af41/cs3/af21`; bulk is policed at 5 Mbit/s, conform → AF11, exceed → drop |
| `PM-LAB-QUEUE-OUT` | voice `priority percent 10`; video `bandwidth percent 20`; signaling 5%; critical 15% + WRED; bulk 10% + WRED; `class-default fair-queue` |
| `PM-LAB-SHAPE-OUT` | `shape average 80000000` then `service-policy PM-LAB-QUEUE-OUT` |

Attachments:

- Edge marking (`PM-LAB-MARK-IN` input): R1 `Fa1/0` and `Fa2/0`.
- Legacy transit queueing (`PM-LAB-QUEUE-OUT` output): R1 `Fa0/0`/`Fa0/1`,
  R2 `Fa0/0`/`Fa0/1`, R3 `Fa0/0`/`Fa0/1`.
- Dedicated QoS links (`PM-LAB-SHAPE-OUT` output): R1 `Fa3/0`, R2
  `Fa1/0`/`Fa2/0`, R3 `Fa1/0`.

Files: `scripts/ios/qos-R{1,2,3}.cmd`; rollback files
`scripts/ios/qos-rollback-R{1,2,3}.cmd`. Pre-change `show running-config`
snapshots are in `~/lab-backups/R{1,2,3}-pre-qos-v2.cfg` (mode 600, outside the
repo, so no secrets are committed).

## Verified from the router CLI

- OSPF **10/10 FULL** after applying the policy, still FULL after the failover
  test.
- R1 `Fa3/0` hierarchical shaping is active: `shape (average) cir 80000000,
  bc 320000, be 320000`, child policy `PM-LAB-QUEUE-OUT`.
- Per-class counters on R1 `Fa3/0` after one packet burst per class:

| Class | DSCP | Packets |
|---|---|---|
| Voice | EF (46) | 106 |
| Video | AF41 (34) | 200 |
| Signaling | CS3 (24) | 200 |
| Critical | AF21 (18) | 2134 (includes the SSH management session) |
| Bulk | AF11 (10) | 200 (policer: 200 conformed, 0 exceeded) |

- All queues reported 0 drops at idle; the priority class showed `b/w exceed
  drops: 0`.

## Failover behaviour (QoS link cut)

The link was cut by shutting both ends in parallel (a real cable-cut
simulation, not a one-sided shutdown):

| Test | Result |
|---|---|
| 150 pings at 0.2 s interval while R1 `Fa3/0` + R2 `Fa1/0` were shut for ~10 s | **120/150 received (20% loss)**, one gap of **6.36 s**, then traffic resumed over the legacy triangle |
| Recovery | R1/R2 adjacency returned to FULL; shaping policy still attached; 0% loss after recovery |

A one-sided shutdown test produced 43.75% loss because the far end kept its
OSPF adjacency and kept sending replies into the dead link until the 40 s dead
timer. That is expected OSPF behaviour and is why the documented test shuts
both ends.

## Switch evidence still to be captured from the GNS3 console

The GNS3 server and switch consoles are on the Windows host and are not
reachable from Kali (management ports filtered). Run these on SW12/SW23 and
paste the output into the report:

```
show interfaces status
show spanning-tree vlan 1
show spanning-tree root
```

Expected: four router-facing ports `connected` in VLAN 1; one root bridge
(SW12 or SW23) and one of the two inter-switch links in `BLK`/`Altn` state.
Because the `NM-16ESW` lacks `spanning-tree mode`, `show spanning-tree` reports
802.1D/PVST+ output, not RSTP.

## Scope and containment

No NAT, default route, IP address, VM adapter or Windows firewall setting was
changed. Kali `eth0` is still `192.168.29.129/24` with default gateway
`192.168.29.2`; lab routes are unchanged. The new links are lab-only
`10.0.0.12/30` and `10.0.0.16/30`.

## Related files

- `scripts/ios/qos-R{1,2,3}.cmd`, `scripts/ios/qos-rollback-R{1,2,3}.cmd`
- `scripts/ios/R{1,2,3}.cfg` (sanitised running-config snapshots)
- `docs/ip-plan.md` §"QoS overlay"
- `docs/runbook.md` §13
