conf t
ip domain name lab.local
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
access-list 20 permit 192.168.29.129
access-list 20 deny any log
enable secret CHANGE_ME_ENABLE
username admin privilege 15 secret CHANGE_ME_ADMIN
ip ssh version 2
end
write
