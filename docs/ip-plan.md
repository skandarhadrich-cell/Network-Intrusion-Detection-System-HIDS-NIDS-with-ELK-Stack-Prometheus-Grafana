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

## Router interlinks — `10.0.0.0/24`

| Link | Subnet | R1 side | peer side |
|---|---|---|---|
| R1 ↔ R2 | `10.0.12.0/30` | `.1` | R2 `.2` |
| R2 ↔ R3 | `10.0.23.0/30` | R2 `.1` | R3 `.2` |
| R1 ↔ R3 | `10.0.13.0/30` | `.1` | R3 `.2` |
| Loopbacks | `/32` | R1 `1.1.1.1`, R2 `2.2.2.2`, R3 `3.3.3.3` | OSPF id, SNMP/syslog source |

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
                                   10.0.12.0/30 .1 │   │ .1 10.0.13.0/30
                                        ┌───────────┘   └──────────┐
                                   ┌────┴────┐                ┌────┴────┐
                                   │   R2    │ .1 10.0.23.0/30│   R3    │
                                   │ lo 2.2.2.2│──────────────│ lo 3.3.3.3│
                                   └─────────┘        .2      └─────────┘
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
