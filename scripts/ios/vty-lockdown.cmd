write
conf t
line vty 0 4
 access-class 20 in
 login local
 exec-timeout 10 0
 logging synchronous
end
write
conf t
line vty 0 4
 transport input ssh
end
write
