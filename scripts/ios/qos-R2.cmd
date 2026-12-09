# Phase 8 (rev 2) — multi-class QoS on R2.
# Lab-only. Does not change addressing, routing or the OSPF triangle.
# New QoS links: R2 Fa1/0 (10.0.0.14/30) and Fa2/0 (10.0.0.17/30).
conf t
! remove the Phase 8 single-class policy if present
interface FastEthernet0/0
 no service-policy input PM-LAB-MARK-IN
 no service-policy output PM-LAB-QUEUE-OUT
 exit
interface FastEthernet0/1
 no service-policy input PM-LAB-MARK-IN
 no service-policy output PM-LAB-QUEUE-OUT
 exit
interface FastEthernet1/0
 no service-policy output PM-LAB-SHAPE-OUT
 exit
interface FastEthernet2/0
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
! classification ACLs (kept for parity; marking is done at the edge on R1)
ip access-list extended ACL-LAB-VOICE
 permit icmp any any
ip access-list extended ACL-LAB-VIDEO
 permit tcp any any eq 80
 permit tcp any any eq 443
ip access-list extended ACL-LAB-SIGNALING
 permit udp any any eq 53
 permit tcp any any eq 53
ip access-list extended ACL-LAB-CRITICAL
 permit tcp any any eq 22
 permit tcp any any eq 3389
ip access-list extended ACL-LAB-BULK
 permit tcp any any eq 20
 permit tcp any any eq 21
 permit tcp any any eq 5001
class-map match-any CM-LAB-MARK-VOICE
 match access-group name ACL-LAB-VOICE
class-map match-any CM-LAB-MARK-VIDEO
 match access-group name ACL-LAB-VIDEO
class-map match-any CM-LAB-MARK-SIGNALING
 match access-group name ACL-LAB-SIGNALING
class-map match-any CM-LAB-MARK-CRITICAL
 match access-group name ACL-LAB-CRITICAL
class-map match-any CM-LAB-MARK-BULK
 match access-group name ACL-LAB-BULK
class-map match-any CM-LAB-VOICE
 match dscp ef
class-map match-any CM-LAB-VIDEO
 match dscp af41
class-map match-any CM-LAB-SIGNALING
 match dscp cs3
class-map match-any CM-LAB-CRITICAL
 match dscp af21
class-map match-any CM-LAB-BULK
 match dscp af11
policy-map PM-LAB-MARK-IN
 class CM-LAB-MARK-VOICE
  set dscp ef
 class CM-LAB-MARK-VIDEO
  set dscp af41
 class CM-LAB-MARK-SIGNALING
  set dscp cs3
 class CM-LAB-MARK-CRITICAL
  set dscp af21
 class CM-LAB-MARK-BULK
  police cir 5000000 conform-action set-dscp-transmit af11 exceed-action drop
policy-map PM-LAB-QUEUE-OUT
 class CM-LAB-VOICE
  priority percent 10
 class CM-LAB-VIDEO
  bandwidth percent 20
 class CM-LAB-SIGNALING
  bandwidth percent 5
 class CM-LAB-CRITICAL
  bandwidth percent 15
  random-detect
 class CM-LAB-BULK
  bandwidth percent 10
  random-detect
 class class-default
  fair-queue
policy-map PM-LAB-SHAPE-OUT
 class class-default
  shape average 80000000
  service-policy PM-LAB-QUEUE-OUT
! attach (transit side trusts DSCP; no edge marking on R2)
interface FastEthernet0/0
 service-policy output PM-LAB-QUEUE-OUT
 exit
interface FastEthernet0/1
 service-policy output PM-LAB-QUEUE-OUT
 exit
interface FastEthernet1/0
 service-policy output PM-LAB-SHAPE-OUT
 exit
interface FastEthernet2/0
 service-policy output PM-LAB-SHAPE-OUT
 exit
end
write
show policy-map
show ip ospf neighbor
