conf t
service timestamps debug datetime msec localtime show-timezone
service timestamps log datetime msec localtime show-timezone
service password-encryption
no ip source-route
clock timezone CET 1
banner motd #ENIT HIDS/NIDS lab - authorized access only#
access-list 30 permit 192.168.29.129
access-list 30 deny any log
snmp-server community SNMP_COMMUNITY RO 30
snmp-server location ENIT-lab-GNS3
snmp-server contact admin@lab.local
snmp-server host 192.168.29.129 version 2c SNMP_COMMUNITY
snmp-server enable traps snmp linkdown linkup coldstart warmstart
snmp-server enable traps config
snmp-server ifindex persist
ntp server 192.168.29.129
logging buffered 16384
logging trap informational
logging host 192.168.29.129
logging source-interface FastEthernet1/0
access-list 20 permit 192.168.29.129
access-list 20 deny any log
access-list 120 deny ip any host 192.168.29.1
access-list 120 deny ip any host 192.168.29.2
access-list 120 deny ip any host 192.168.29.254
access-list 120 permit ip any any
interface FastEthernet1/0
 ip access-group 120 in
service dhcp
ip dhcp excluded-address 192.168.29.1 192.168.29.59
ip dhcp excluded-address 192.168.29.80 192.168.29.254
ip dhcp pool LAB-CLIENTS
 network 192.168.29.0 255.255.255.0
 default-router 192.168.29.20
 dns-server 192.168.29.2
 domain-name lab.local
 lease 0 2
enable secret CHANGE_ME_ENABLE
username admin privilege 15 secret CHANGE_ME_ADMIN
ip ssh version 2
end
write
