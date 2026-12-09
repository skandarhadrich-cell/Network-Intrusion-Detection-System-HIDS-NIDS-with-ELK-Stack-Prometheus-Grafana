# Phase 8 (rev 2) rollback — R1. Removes the multi-class QoS policy.
# It does not change addressing, routing, ACL 20/30/120 or OSPF.
conf t
interface FastEthernet1/0
 no service-policy input PM-LAB-MARK-IN
 exit
interface FastEthernet2/0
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
interface FastEthernet3/0
 no service-policy output PM-LAB-SHAPE-OUT
 exit
no policy-map PM-LAB-SHAPE-OUT
no policy-map PM-LAB-QUEUE-OUT
no policy-map PM-LAB-MARK-IN
no class-map CM-LAB-MARK-VOICE
no class-map CM-LAB-MARK-VIDEO
no class-map CM-LAB-MARK-SIGNALING
no class-map CM-LAB-MARK-CRITICAL
no class-map CM-LAB-MARK-BULK
no class-map CM-LAB-VOICE
no class-map CM-LAB-VIDEO
no class-map CM-LAB-SIGNALING
no class-map CM-LAB-CRITICAL
no class-map CM-LAB-BULK
no class-map CM-LAB-ICMP
no ip access-list extended ACL-LAB-VOICE
no ip access-list extended ACL-LAB-VIDEO
no ip access-list extended ACL-LAB-SIGNALING
no ip access-list extended ACL-LAB-CRITICAL
no ip access-list extended ACL-LAB-BULK
no ip access-list extended ACL-LAB-ICMP
end
write
show policy-map
show ip ospf neighbor
