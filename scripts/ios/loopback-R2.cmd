conf t
interface Loopback0
 ip address 2.2.2.2 255.255.255.255
 ip ospf 1 area 0
end
write
