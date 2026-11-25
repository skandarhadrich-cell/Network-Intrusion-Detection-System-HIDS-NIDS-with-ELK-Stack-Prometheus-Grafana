# IP plan and topology

Discovered 2026-11-24 on Kali (`eth0`), VMnet8 NAT. Nothing in VMware's Virtual
Network Editor was modified.

## VMnet8 NAT segment — `192.168.29.0/24`

| Host | Address | MAC / note | Target? |
|---|---|---|---|
| Windows host adapter (VMnet8) | `192.168.29.1` | `00:50:56:c0:00:08` | **never** |
| NAT gateway + DNS | `192.168.29.2` | `00:50:56:f9:9c:43` | **never** |
| R1 `f0/0` (via SW1 + GNS3 Cloud) | `192.168.29.20` | static, outside DHCP pool | yes (scan / SSH brute force) |
| Windows 10 victim | `192.168.29.21` | static, **no gateway, no DNS** | yes |
| Spare (2nd Linux target / FreeRADIUS) | `192.168.29.22` | optional, unused | — |
| Kali `eth0` | `192.168.29.129` | DHCP, lease 1800 s | — |
| VMware DHCP pool | `.128 – .253` | do not use for statics | — |
| VMware DHCP server | `192.168.29.254` | `00:50:56:f4:ef:c7` | **never** |

Static range for lab devices: **`.3 – .127`**. Verified: `.20` and `.21` are
outside the VMware DHCP pool.

## Router interlinks — three point-to-point `/30`s

Verified from the running configs on 2026-11-25. Each cable has its own subnet,
so there is exactly one route to each neighbour (no proxy-ARP ambiguity).

| Link | Subnet | R1 side | peer side |
|---|---|---|---|
| R1 `Fa0/0` ↔ R2 `Fa0/0` | `10.0.0.0/30` | `10.0.0.1` | R2 `10.0.0.2` |
| R2 `Fa0/1` ↔ R3 `Fa0/0` | `10.0.0.4/30` | R2 `10.0.0.5` | R3 `10.0.0.6` |
| R3 `Fa0/1` ↔ R1 `Fa0/1` | `10.0.0.8/30` | `10.0.0.10` | R3 `10.0.0.9` |
| Loopbacks | `/32` | R1 `1.1.1.1`, R2 `2.2.2.2`, R3 `3.3.3.3` | OSPF router-id, SNMP/syslog source |

OSPF area 0, `passive-interface default` + `no passive-interface` on the two
transit ports of each router, `passive-interface FastEthernet1/0` on R1.
All six adjacencies reached `FULL` after Phase 2.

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
3. **Victim VM has no default gateway and no DNS** — it can only talk to
   `192.168.29.0/24` (Kali = Wazuh manager, R1).
4. **Nothing is bridged to the physical LAN**: the GNS3 Cloud node binds to the
   VMware VMnet8 adapter, not to a physical NIC.
5. Kali and the Windows VM reach the routers' `10.0.x` links through R1:

```bash
# Kali (transient, does not touch the NetworkManager profile)
sudo ip route add 10.0.0.0/24 via 192.168.29.20 dev eth0
```
```cmd
:: Windows victim (persistent)
route add 10.0.0.0 mask 255.255.255.0 192.168.29.20 -p
```

## Cabling

```
                  Windows 10 host — VMware Workstation
      ┌───────────────────────────────────────────────────────────┐
      │  VMnet8 (NAT)  192.168.29.0/24                            │
      │   .1 host adapter     .2 NAT gw/DNS     .254 vmnet DHCP   │
      └───┬────────────────────┬──────────────────────┬───────────┘
          │                    │                      │
  ┌───────┴────────┐  ┌────────┴────────┐   ┌─────────┴──────────┐
  │ Kali  .129     │  │ Win10  .21      │   │ GNS3 Cloud node    │
  │ eth0 (DHCP)    │  │ Wazuh + Sysmon  │   │ = "VMnet8" adapter │
  │ Suricata, ELK  │  │ (no gateway)    │   │ (Npcap, promisc)   │
  └────────────────┘  └─────────────────┘   └─────────┬──────────┘
                                                      │
                                                 ┌────┴────┐
                                                 │   SW1   │
                                                 └────┬────┘
                                                      │ f0/0  .20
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

GNS3 notes: prefer **c3725** (RAM). R1 needs 4 ports → add `NM-1FE-TX` in slot 1
(`f1/0`); R2/R3 use onboard `f0/0`, `f0/1`. Cloud node → "VMware Network Adapter
VMnet8"; install Npcap with *WinPcap API-compatible mode*.

## NIDS coverage (measured, see `docs/evidence/step2-visibility-findings.md`)

Promiscuous mode works on `eth0`, but VMware's VMnet8 switch is a learning
switch: Kali sees **Kali-sourced, Kali-destined and broadcast** traffic only.

- All attack scenarios are launched from Kali toward `.20` / `.21` → visible. ✅
- Router-to-router evidence (OSPF convergence, QoS) comes from **GNS3 link
  captures**, not Suricata live capture. Optional: replay them offline with
  `suricata -r`.
