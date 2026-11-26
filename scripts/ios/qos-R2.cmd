# Phase 8 — QoS classification, marking and queueing on R2.
conf t
ip access-list extended ACL-LAB-ICMP
 permit icmp any any
 exit
class-map match-any CM-LAB-ICMP
 match access-group name ACL-LAB-ICMP
 exit
policy-map PM-LAB-MARK-IN
 class CM-LAB-ICMP
  set dscp ef
 exit
policy-map PM-LAB-QUEUE-OUT
 class CM-LAB-ICMP
  priority percent 10
 class class-default
  fair-queue
 exit
interface FastEthernet0/0
 service-policy input PM-LAB-MARK-IN
 service-policy output PM-LAB-QUEUE-OUT
 exit
interface FastEthernet0/1
 service-policy input PM-LAB-MARK-IN
 service-policy output PM-LAB-QUEUE-OUT
 exit
end
write
show policy-map PM-LAB-QUEUE-OUT
