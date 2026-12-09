# IP plan and topology

Discovered 2026-11-24 on Kali (`eth0`), VMnet8 NAT. Nothing in VMware's Virtual
Network Editor was modified.

## VMnet8 NAT segment — `192.168.29.0/24`

| Host | Address | MAC / note | Target? |
|---|---|---|---|
| Windows host adapter (VMnet8) | `192.168.29.1` | `00:50:56:c0:00:08` | **never** |
| NAT gateway + DNS | `192.168.29.2` | `00:50:56:f9:9c:43` | **never** |
| R1 `Fa1/0` (via SW1 + GNS3 Cloud) | `192.168.29.20` | static, outside DHCP pool | yes (scan / SSH brute force) |
| ~~Windows 10 victim~~ | ~~`192.168.29.21`~~ | **moved** to `192.168.56.21`, see below | — |
| Spare (2nd Linux target / FreeRADIUS) | `192.168.29.22` | optional, unused | — |
| Kali `eth0` | `192.168.29.129` | DHCP, lease 1800 s | — |
| VMware DHCP pool | `.128 – .253` | do not use for statics | — |
| VMware DHCP server | `192.168.29.254` | `00:50:56:f4:ef:c7` | **never** |

Static range for lab devices: **`.3 – .127`**. Verified: `.20` is outside the
VMware DHCP pool.

## Victim segment — `192.168.56.0/24` (VirtualBox Host-Only)

The FLARE-VM victim sits on its own L2 segment behind R1 `Fa2/0`. R1 is the only
router there, and `Fa2/0` runs in OSPF area 0 as a **passive** interface.

| Host | Address | Note | Target? |
|---|---|---|---|
| Windows host adapter (Host-Only) | `192.168.56.1` | `0a:00:27:00:00:0e`, host stack only | **never** |
| R1 `Fa2/0` | `192.168.56.2` | static, passive OSPF | yes (scan / brute force) |
| FLARE-VM Adapter 2 | `192.168.56.21` | static, **no gateway, no DNS** | yes |
| VirtualBox DHCP server | `192.168.56.100` | pool `.101 – .254` | **never** |
| FLARE-VM Adapter 1 (NAT) | `10.0.2.15` | preserved as-is, gateway `10.0.2.2` | **never** |

Verified 2026-11-25: Kali → `.21` 4/4 (13–20 ms), R1 → `.21` 4/5, Windows host →
`.21` 4/4. `.1` is unreachable from the lab by design (Windows firewall on the
host-only adapter).

The victim reaches Kali through a persistent host route, which never touches its
NAT default:

```cmd
route add 192.168.29.0 mask 255.255.255.0 192.168.56.2 -p
```

**Containment deviation (must be stated in the report).** FLARE-VM keeps Adapter
1 on VirtualBox NAT, so the victim has internet access. The policy-contained
lab segment covers VMnet8 **and** `192.168.56.0/24`, but the victim itself is
**not** internet-contained. Adapter 1 is never a target.

## Router interlinks — three point-to-point `/30`s

Verified from the running configs on 2026-11-25. Each cable has its own subnet,
so there is exactly one route to each neighbour (no proxy-ARP ambiguity).

| Link | Subnet | R1 side | peer side |
|---|---|---|---|
| R1 `Fa0/0` ↔ R2 `Fa0/0` | `10.0.0.0/30` | `10.0.0.1` | R2 `10.0.0.2` |
| R2 `Fa0/1` ↔ R3 `Fa0/0` | `10.0.0.4/30` | R2 `10.0.0.5` | R3 `10.0.0.6` |
| R3 `Fa0/1` ↔ R1 `Fa0/1` | `10.0.0.8/30` | `10.0.0.10` | R3 `10.0.0.9` |
| Loopbacks | `/32` | R1 `1.1.1.1`, R2 `2.2.2.2`, R3 `3.3.3.3` | OSPF router-id, SNMP/syslog source |

OSPF area 0, `passive-interface default` + `no passive-interface` on each
transit port (`Fa0/0`, `Fa0/1` and, on R1/R2/R3, the new QoS ports).
`FastEthernet1/0` (R1 management) and `FastEthernet2/0` (R1 victim segment)
stay passive. The three triangle adjacencies reached `FULL` in Phase 2; after
the QoS overlay (2026-12-09) there are **10/10 FULL adjacency entries** across
five links.

### QoS overlay — SW12 and SW23 (2026-12-09)

Per the professor's feedback, two extra point-to-point links carry the QoS
traffic and are preferred by OSPF. Each link is one L2 domain built from two
c3725 + `NM-16ESW` switches, with a deliberate two-link inter-switch loop so
that spanning tree has something to block.

| Link | Subnet | R1 side | peer side |
|---|---|---|---|
| R1 `Fa3/0` ↔ R2 `Fa1/0` (via SW12) | `10.0.0.12/30` | `10.0.0.13` | R2 `10.0.0.14` |
| R2 `Fa2/0` ↔ R3 `Fa1/0` (via SW23) | `10.0.0.16/30` | — | R2 `10.0.0.17`, R3 `10.0.0.18` |

- The old triangle links keep `ip ospf cost 100`; the new links use the default
  cost 1, so transit traffic prefers the QoS paths. The triangle remains the
  failover path.
- Switches: Cisco c3725, `12.4(15)T14 ADVENTERPRISEK9-M`, `NM-16ESW` module.
  Switchports are `Fa1/0`–`Fa1/15`; `Fa0/0`/`Fa0/1` are routed ports and are
  not used for L2.
- Cabling: SW12 `Fa1/0`→R1 `Fa3/0`, `Fa1/1`→R2 `Fa1/0`, `Fa1/2`/`Fa1/3`→SW23;
  SW23 `Fa1/0`→R2 `Fa2/0`, `Fa1/1`→R3 `Fa1/0`, `Fa1/2`/`Fa1/3`→SW12. CDP
  confirmed all four router-facing ports and both inter-switch links.
- **Spanning-tree limitation:** the Dynamips `NM-16ESW` implements 802.1D
  PVST+ only and has no `spanning-tree mode` command, so RSTP/Rapid-PVST
  cannot be enabled on this emulated switch. PVST+ root and blocked-port
  behaviour is used now; on real Catalyst hardware the equivalent command is
  `spanning-tree mode rapid-pvst`. True RSTP needs Cisco IOU L2 (GNS3 VM) or
  another L2 platform.
- QoS policy: multi-class DSCP marking at the R1 edge, LLQ/CBWFQ/WRED on the
  legacy transit links, and hierarchical shaping (`shape average 80 Mbit/s`)
  plus the queueing policy on the new QoS links. Details in
  `docs/evidence/phase8-qos.md`.

Measured from Kali (3 pings, `-i 0.3`):

| Target | Path | min / avg / max (mdev) |
|---|---|---|
| `192.168.29.20` | R1 `Fa1/0` | 4.2 / 10.6 / 18.1 ms (4.0) |
| `10.0.0.1` | R1 `Fa0/0` | 2.4 / 9.8 / 16.7 ms (3.9) |
| `10.0.0.10` | R1 `Fa0/1` | 9.4 / 11.0 / 12.6 ms (1.6) |
| `10.0.0.2` | R2 `Fa0/0`, one hop | 32.3 / 41.4 / 44.6 ms |
| `10.0.0.6` | R3 `Fa0/0`, two hops | 32.2 / 41.6 / 46.6 ms |
| `1.1.1.1` / `2.2.2.2` / `3.3.3.3` | loopbacks | 0 % loss, ~10 / ~41 / ~41 ms |

**Emulation floor:** each Dynamips hop costs ~10 ms with 4–5 ms jitter. Phase 8
`tc netem` impairments must be reported *relative to this baseline* (e.g. "netem
adds 50 ms ±2 ms on top of a 41 ms emulated RTT"), otherwise the numbers look
broken.

**Why one-hop targets vary:** `show ip cef 10.0.0.6` on R1 lists **two**
equal-cost nexthops — `10.0.0.2` via `Fa0/0` and `10.0.0.9` via `Fa0/1`. The
triangle has two equal-cost OSPF paths to the R2–R3 `/30`, so CEF hashes each
flow over either path. That is correct ECMP behaviour, not a routing defect, and
it explains the spread (direct ≈10 ms, via R2 ≈41 ms). Report latency as a
range, not a single value.

## Routing rules that keep the lab contained

1. **No router has a default route.** R1 reaches `192.168.29.0/24` as a connected
   network; R2/R3 learn everything through OSPF. The routers therefore cannot
   reach the internet.
2. **No NAT / masquerade rules** for `192.168.29.0/24` or `10.0.0.0/24` on Kali
   or the routers. `ip_forward=1` on Kali is inherited from the distro and does
   not forward anything by itself.
3. **Victim Adapter 2 has no gateway and no DNS** — it reaches the lab through
   `192.168.56.2` (R1). Its Adapter 1 keeps VirtualBox NAT (`10.0.2.15` →
   `10.0.2.2`); that path is preserved as-is and is never a target.
4. **Nothing is bridged to the physical LAN**: the GNS3 Cloud nodes bind to
   virtual adapters only (VMnet8, VirtualBox Host-Only), never to a physical NIC.
5. Kali and the victim reach the routers' `10.0.x` links through R1. Kali's
   routes are installed by the NetworkManager dispatcher
   `scripts/networkmanager/90-lab-routes`, so they survive reboot and every
   `nmcli` reload:

```bash
# Kali — installed once, then reapplied automatically on eth0 up / dhcp4-change
sudo install -o root -g root -m 0755 \
  scripts/networkmanager/90-lab-routes /etc/NetworkManager/dispatcher.d/90-lab-routes
ip route show | grep -E '10\.0\.0\.0/24|192\.168\.56\.0/24|2\.2\.2\.2|3\.3\.3\.3'
```
```cmd
:: Victim (persistent; the NAT default route is untouched)
route add 192.168.29.0 mask 255.255.255.0 192.168.56.2 -p
route add 10.0.0.0    mask 255.255.255.0 192.168.56.2 -p
```

## Cabling

```
                  Windows 10 host — VMware Workstation
      ┌───────────────────────────────────────────────────────────┐
      │  VMnet8 (NAT)  192.168.29.0/24                            │
      │   .1 host adapter     .2 NAT gw/DNS     .254 vmnet DHCP   │
      └───┬───────────────────────────────────────────┬───────────┘
          │                                           │
  ┌───────┴────────┐                       ┌──────────┴─────────┐
  │ Kali  .129     │                       │ GNS3 Cloud1        │
  │ eth0 (DHCP)    │                       │ = "VMnet8" adapter │
  │ Suricata, ELK  │                       │ (Npcap, promisc)   │
  └────────────────┘                       └─────────┬──────────┘
                                                     │
                                                ┌────┴────┐
                                                │   SW1   │
                                                └────┬────┘
                                                     │ f1/0  .20
                                                ┌────┴────┐
                                                │   R1    │ lo 1.1.1.1
                                                └──┬───┬──┘
                                  10.0.0.0/30 .1 │   │ .10 10.0.0.8/30
                                       ┌───────────┘   └──────────┐
                                  ┌────┴────┐                ┌────┴────┐
                                  │   R2    │ .5 10.0.0.4/30 │   R3    │
                                  │ lo 2.2.2.2│──────────────│ lo 3.3.3.3│
                                  └─────────┘        .6      └─────────┘
```

Victim segment — a second, independent L2 segment behind R1 `Fa2/0`:

```
   R1 Fa2/0  .2 ──── GNS3 Cloud2 ("Ethernet 2") ──── VBox Host-Only
                                                       192.168.56.0/24
                                                             │
                                                    ┌────────┴──────────┐
                                                    │ FLARE-VM          │
                                                    │ Adapter 2  .21    │
                                                    │ Adapter 1  10.0.2.15│
                                                    │   (NAT, untouched)│
                                                    └───────────────────┘
```

QoS overlay (preferred, OSPF cost 1; the legacy triangle is cost 100 and is
kept as failover):

```
   R1 Fa3/0 ──10.0.0.12/30── SW12 Fa1/0
                                 │ Fa1/1
                                 R2 Fa1/0 10.0.0.14/30

   R2 Fa2/0 ──10.0.0.16/30── SW23 Fa1/0
                                 │ Fa1/1
                                 R3 Fa1/0 10.0.0.18/30

   SW12 Fa1/2 ═══ Fa1/2 SW23    two parallel inter-switch links;
   SW12 Fa1/3 ═══ Fa1/3 SW23    PVST+ blocks one to break the loop
```

GNS3 notes: R1 runs **c7200** (`C7200-ADVENTERPRISEK9-M`, `15.3(3)XB12`) and
needs three `NM-1FE-TX` modules — slot 1 → `Fa1/0` (`192.168.29.20`), slot 2 →
`Fa2/0` (`192.168.56.2`), slot 3 → `Fa3/0` (`10.0.0.13`). R2 uses onboard
`f0/0`, `f0/1` plus two modules (`Fa1/0`, `Fa2/0`); R3 uses onboard `f0/0`,
`f0/1` plus one module (`Fa1/0`). SW12/SW23 are c3725 routers with an
`NM-16ESW` switch module. Install Npcap with *WinPcap API-compatible mode*.

Cloud node port order matters: the link's port index selects the host adapter.
Cloud1 port 2 = "VMware Network Adapter VMnet8"; Cloud2 port 0 must be
"Ethernet 2" (the VirtualBox Host-Only adapter). A cloud port pointing at a
disconnected NIC produces a link that reads up/up while passing nothing — see
P10 in `docs/problems.md`.

## NIDS coverage (measured, see `docs/evidence/step2-visibility-findings.md`)

Promiscuous mode works on `eth0`, but VMware's VMnet8 switch is a learning
switch: Kali sees **Kali-sourced, Kali-destined and broadcast** traffic only.

- All attack scenarios are launched from Kali toward `.20` / `.21` → visible. ✅
  `.21` now sits on `192.168.56.0/24` behind R1, so Kali's frames are addressed to
  R1's MAC; Suricata on `eth0` still sees them because they are Kali-sourced.
- Router-to-router evidence (OSPF convergence, QoS) comes from **GNS3 link
  captures**, not Suricata live capture. Optional: replay them offline with
  `suricata -r`.
