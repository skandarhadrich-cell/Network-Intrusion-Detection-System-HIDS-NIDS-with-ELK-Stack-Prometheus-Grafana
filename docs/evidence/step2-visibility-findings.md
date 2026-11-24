# Step 2 evidence — NIDS visibility on Kali's NAT interface

Date: 2026-11-24
Interface: `eth0`, MAC `00:0c:29:77:14:65`, `192.168.29.129/24`, VMware VMnet8 (NAT)
Tool: `tshark 4.6.4` (unprivileged, user in `wireshark` group)

## Test protocol

1. Passive capture, 45 s, promiscuous **off** → `eth0-baseline-45s.pcapng`
2. `ip link set eth0 promisc on`, idle capture 30 s (no third-party transmitter)
3. Promiscuous **on**, 12 s, while Kali pinged `1.1.1.1` → `eth0-promisc-own-traffic-12s.pcapng`
4. `ip link set eth0 promisc off` (reverted; no config file touched)

## Results

| Capture | Frames | Observed |
|---|---|---|
| Baseline, 45 s, no promisc | 23 | Kali ↔ internet TCP; 9 ARP broadcasts from host `.1`; Kali's DHCP ACK from `.254` |
| Promisc on, 30 s, idle | 0 | no third party transmitting |
| Promisc on, 12 s, own ping | 12 | only Kali ↔ NAT gateway `.2` |

Key observation: during the 45 s baseline the Windows host was actively ARPing
for `.2` and using its own NAT path, yet **none of `.1`'s unicast frames reached
Kali** — even with promiscuous mode enabled. Broadcasts are flooded, unicast is
switched by destination MAC.

## Conclusion

VMware's VMnet8 vSwitch behaves as a **learning switch**, not a hub.
Promiscuous mode is accepted on the guest NIC, but Kali observes only:

- traffic **sourced by** Kali,
- traffic **destined to** Kali,
- **broadcast / multicast** (ARP, DHCP, mDNS, LLMNR).

### Design consequences

1. Every attack scenario in the brief is launched **from Kali** toward `.20` /
   `.21`, so Suricata sees it as an endpoint → detection-rate KPI is valid.
2. Router-to-router evidence (OSPF reconvergence, QoS delay/jitter/loss) comes
   from **GNS3 link captures** (Wireshark/tshark `.pcap` on the virtual links),
   not from Suricata live capture.
3. Optional extra rule testing: replay those pcaps offline with `suricata -r`.
4. Suricata must run with a lab-scoped BPF filter
   (`capture-filter: net 192.168.29.0/24`) so Kali's internet traffic is not
   ingested into the NIDS pipeline.

## Reproduce

```bash
cd ~/hids-nids-lab/docs/evidence
tshark -i eth0 -a duration:45 -q -w /tmp/recheck.pcapng
capinfos -c /tmp/recheck.pcapng
tshark -r /tmp/recheck.pcapng -Y "eth.dst != 00:0c:29:77:14:65" \
       -T fields -e eth.src -e eth.dst -e ip.src -e ip.dst -e _ws.col.Protocol
```
