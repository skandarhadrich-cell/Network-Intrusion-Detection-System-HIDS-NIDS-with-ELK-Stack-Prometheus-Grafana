# Phase 1b — victim segment `192.168.56.0/24` (verified 2026-11-25)

Read-only network work: no router config changed, no VM disk or adapter
modified, VMnet8 and Kali `eth0` untouched.

## 1. Host facts (Windows, PowerShell)

| Item | Value |
|---|---|
| VirtualBox | 7.2.6 |
| Host-only adapter | `VirtualBox Host-Only Ethernet Adapter`, GUID `{8A249275-6E2D-49A9-8D79-EEF127A04312}` |
| Host-only IP | `192.168.56.1/24`, MAC `0a:00:27:00:00:0e`, status Up |
| Host-only DHCP | `.100`, pool `.101–.254`, enabled |
| Host-only adapter count | **1** (the "duplicate adapter" theory was ruled out) |
| Npcap device | `\Device\NPF_{8A249275-…}` = "Ethernet 2" (index 9 of `dumpcap -D`) |
| FLARE-VM | `"Flare VM"`, NIC 1 NAT `08002771492A`, NIC 2 Host-Only `080027173DD9` |

`Get-NetAdapterBinding` on "Ethernet 2": `ms_tcpip`, `INSECURE_NPCAP`,
`oracle_VBoxNetLwf`, `vmware_bridge` all enabled. Npcap capture on that device
works (host↔VM ICMP and ARP observed), so the adapter itself is healthy.

## 2. Root cause — GNS3 Cloud2 port mapping

From `Network_Security_Monitoring.gns3`:

| Cloud | port 0 | port 1 | port 2 |
|---|---|---|---|
| Cloud1 | `Ethernet` (Realtek, disconnected) | `Ethernet 2` | `VMware Network Adapter VMnet8` |
| Cloud2 | `Ethernet` (Realtek, **disconnected**) | `Ethernet 2` | — |

Link: `R1 adapter=2 port=0  <->  Cloud2 adapter=0 port=0` → Cloud2 **port 0 =
the disconnected Realtek NIC**. Frames were injected into an adapter with no
cable, so the link stayed up/up while carrying nothing.

Symptom signature before the fix:

```
R1#show interfaces FastEthernet2/0 | include packets
     0 packets input, 0 bytes
    90 packets output, 9900 bytes, 0 underruns
R1#ping 192.168.56.1 repeat 5   → 0 percent (0/5)
R1#ping 192.168.56.21 repeat 5  → 0 percent (0/5)
host: arp -a → 192.168.56.2  Unreachable
```

tshark on `\Device\NPF_{8A249275…}` showed host↔VM traffic but never a frame
from R1's MAC `ca:01:2a:94:00:1c`.

Fix: remap Cloud2 so the link lands on `Ethernet 2`, then restart the cloud
node. See `docs/problems.md` P10.

## 3. After the fix

```
R1#show interfaces FastEthernet2/0 | include packets
     7 packets input, 638 bytes
   318 packets output, 35366 bytes, 0 underruns

R1#ping 192.168.56.1 repeat 5
Success rate is 0 percent (0/5)          ← Windows firewall, by design

R1#ping 192.168.56.21 repeat 5
!!!!.  Success rate is 80 percent (4/5), min/avg/max = 8/11/20 ms
```

Kali, after adding the host-only route:

```
$ ping -c4 192.168.56.21
4 packets transmitted, 4 received, 0% packet loss
rtt min/avg/max/mdev = 13.069/16.244/20.502/2.688 ms

$ traceroute -n -w2 -q1 192.168.56.21
 1  192.168.29.20   5.167 ms
 2  192.168.56.21  15.534 ms
```

Forward-path proof (Kali pings, R1 `Fa2/0` output counter):

```
before: 342 packets output
after:  347 packets output        (+5 = 4 ICMP + 1 ARP)
```

## 4. Victim route (persistent)

```cmd
route add 192.168.29.0 mask 255.255.255.0 192.168.56.2 -p
```

```
Active Routes:
192.168.29.0   255.255.255.0   192.168.56.2   192.168.56.21   26
Persistent Routes:
192.168.29.0   255.255.255.0   192.168.56.2        1
0.0.0.0/0 → 10.0.2.2 unchanged
```

## 5. Kali routes — persistent dispatcher

`scripts/networkmanager/90-lab-routes` installed at
`/etc/NetworkManager/dispatcher.d/90-lab-routes` (root:root 0755).

Proof (routes deleted, then the dispatcher re-ran):

```
--- after delete ---
(none)
--- after dispatcher ---
2.2.2.2 via 192.168.29.20 dev eth0
3.3.3.3 via 192.168.29.20 dev eth0
10.0.0.0/24 via 192.168.29.20 dev eth0
192.168.56.0/24 via 192.168.29.20 dev eth0

$ journalctl -t lab-routes
Nov 25 21:53:31 Lali lab-routes[301888]: installed lab routes via 192.168.29.20 on eth0
```

## 6. Regression check after all changes

```
R1 OSPF: 2/2 neighbours FULL/DR (R2 via Fa0/0, R3 via Fa0/1)
R1 route 192.168.56.0/24 → directly connected, FastEthernet2/0
Kali → 10.0.0.2 / 10.0.0.6 / 1.1.1.1 / 2.2.2.2 / 3.3.3.3 → 0 % loss
```

`scripts/check-lab.sh` reports OK on all four lab routes, the dispatcher, and
reachability of `.20`, `.56.2`, `.56.21`.
