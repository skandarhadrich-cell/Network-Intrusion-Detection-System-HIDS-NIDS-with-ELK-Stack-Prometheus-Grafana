# Phase 8 rollback — R1. Restores the pre-QoS configuration.
conf t
interface FastEthernet1/0
 no service-policy input PM-LAB-MARK-IN
 exit
interface FastEthernet0/0
 no service-policy input PM-LAB-MARK-IN
 no service-policy output PM-LAB-QUEUE-OUT
 exit
interface FastEthernet0/1
 no service-policy input PM-LAB-MARK-IN
 no service-policy output PM-LAB-QUEUE-OUT
 exit
no policy-map PM-LAB-MARK-IN
no policy-map PM-LAB-QUEUE-OUT
no class-map CM-LAB-ICMP
no ip access-list extended ACL-LAB-ICMP
end
write
show ip ospf neighbor
