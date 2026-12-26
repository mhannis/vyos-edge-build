set -eu
vppctl set acl-plugin acl index 0 permit src 192.0.2.2/32 dst 198.51.100.2/32 proto 6, deny src 0.0.0.0/0 dst 0.0.0.0/0
vppctl show acl-plugin policy
vppctl set acl-plugin policy acl 0 position 0 id 10 reject 1 log 1
vppctl set acl-plugin policy acl 0 position 0 id 10 reject 0 log 1
vppctl set acl-plugin policy acl 0 position 1 id 20 reject 0 log 1
vppctl set acl-plugin interface host-lan input acl 0
ip netns exec lan python3 /tmp/fromlan 192.0.2.2
sleep 0.4
vppctl show acl-plugin policy
journalctl -t vpp-acl -n 5 -o cat --no-pager
vppctl set acl-plugin interface host-lan input acl 0 del
vppctl set acl-plugin acl index 0 deny src 0.0.0.0/0 dst 0.0.0.0/0
vppctl show acl-plugin policy
vppctl show nat44 addresses
vppctl nat44 plugin disable
vppctl show nat44 static mappings
vppctl show version
