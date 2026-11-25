# Phase 2 verification — router services

Date: 2026-11-25 · Kali `192.168.29.129` → R1 `.20`, R2 `10.0.0.2`, R3 `10.0.0.6`

Raw transcripts: `docs/evidence/after/R{1,2,3}-verify.log`, `R{1,2,3}-services.log`,
`R{1,2,3}-keys.log`, `R{1,2,3}-lockdown.log`, `R{1,2,3}-loopback.log`.

## 1. OSPF — six adjacencies, all FULL

```
R1# show ip ospf neighbor
3.3.3.3   1  FULL/DR   00:00:38  10.0.0.9   FastEthernet0/1
2.2.2.2   1  FULL/DR   00:00:38  10.0.0.2   FastEthernet0/0

R2# show ip ospf neighbor
3.3.3.3   1  FULL/DR   00:00:38  10.0.0.6   FastEthernet0/1
1.1.1.1   1  FULL/BDR  00:00:38  10.0.0.1   FastEthernet0/0

R3# show ip ospf neighbor
1.1.1.1   1  FULL/BDR  00:00:35  10.0.0.10  FastEthernet0/1
2.2.2.2   1  FULL/BDR  00:00:32  10.0.0.5   FastEthernet0/0
```

## 2. Loopbacks created in Phase 2 and reachable from Kali

```
1.1.1.1    3 packets transmitted, 3 received, 0% packet loss
2.2.2.2    3 packets transmitted, 3 received, 0% packet loss
3.3.3.3    3 packets transmitted, 3 received, 0% packet loss
```

`Loopback0` `/32` is advertised with `ip ospf 1 area 0`; it is the router-id and
the intended source for SNMP/syslog.

## 3. ECMP is expected in the triangle

```
R1# show ip cef 10.0.0.6
10.0.0.4/30
  nexthop 10.0.0.2 FastEthernet0/0
  nexthop 10.0.0.9 FastEthernet0/1
```

Two equal-cost paths to the R2–R3 `/30`. CEF hashes per flow, so a target on
that link answers in ~10 ms or ~41 ms depending on the chosen path. Not a fault.

## 4. Management plane

| Check | Result |
|---|---|
| `nc -z host 22` | open on `.20`, `10.0.0.2`, `10.0.0.6` |
| `nc -z host 23` | **closed** on all three (telnet disabled) |
| `ssh admin@host "show ip ssh"` | `SSH Enabled - version 2.0` |
| `snmpget -v2c -c … -On host 1.3.6.1.2.1.1.1.0` | IOS 15.3(3)XB12 string |
| `show snmp` | contact/location set, community restricted by ACL 30 |

## 5. Time and logs

```
R1/R2/R3# show ntp status
Clock is synchronized, stratum 4, reference is 192.168.29.129
```

```
# Kali
$ sudo tail -1 /var/log/lab/routers.log
192.168.29.20 Nov 25 01:26:45 32: ... %SYS-5-CONFIG_I: Configured from console by admin on vty0 (192.168.29.129)
```

## 6. DHCP

```
nmap --script broadcast-dhcp-discover -e eth0

| IP Offered: 192.168.29.60
| Server Identifier: 192.168.29.20      ← R1 pool
| Router: 192.168.29.20
| Domain Name Server: 192.168.29.2
```

VMware's `.254` also answers (offers `.130`, router `.2`) — expected on VMnet8.
The lab victim uses a static `.21`, so it never takes a DHCP lease.

## 7. Containment still holds

- No default route on any router (`show ip route` shows only connected + OSPF).
- ACL 120 on R1 `Fa1/0` inbound drops traffic to `.1`, `.2`, `.254`.
- VTY ACL 20 permits only `192.168.29.129`.
- SNMP ACL 30 permits only `192.168.29.129`.
