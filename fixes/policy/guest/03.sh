set -eu
sed 's/198.51.100.1/198.51.100.2/g;s/8443/9080/g' /tmp/test >/tmp/fromlan
ip netns exec lan python3 /tmp/fromlan 192.0.2.2
vppctl set acl-plugin acl deny src 192.0.2.2/32 dst 198.51.100.2/32, permit src 0.0.0.0/0 dst 0.0.0.0/0
vppctl set acl-plugin policy acl 0 position 0 id 20 reject 1 log 1
vppctl set acl-plugin policy acl 0 position 1 id 30 reject 0 log 1
vppctl set acl-plugin interface host-lan input acl 0
vppctl show acl-plugin policy
ip netns exec lan python3 /tmp/fromlan 192.0.2.2
ip netns exec lan ping -c1 -W1 198.51.100.2|tail -3
ip netns exec wan python3 /tmp/test 198.51.100.2
sleep 1
vppctl show acl-plugin policy
journalctl -t vpp-acl -n 6 -o cat --no-pager
vppctl show errors|grep -E 'tcp4-reset|icmp-error|ACL deny' || true
tail -4 /tmp/vlog
