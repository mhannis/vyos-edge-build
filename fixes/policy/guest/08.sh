set -eu
vppctl set acl-plugin acl deny src 192.0.2.2/32 dst 198.51.100.2/32, permit src 0.0.0.0/0 dst 0.0.0.0/0
vppctl set acl-plugin policy acl 2 position 0 id 99 reject 1 log 1
vppctl set acl-plugin interface host-lan input acl 2
vppctl show acl-plugin policy
sleep 1.2
ip netns exec lan python3 - <<'PY'
import socket
with socket.socket(type=socket.SOCK_DGRAM) as s:
 s.bind(('192.0.2.2',0))
 for i in range(130):s.sendto(b'test',('198.51.100.2',9080))
PY
sleep 1.2
vppctl show acl-plugin policy
ip netns exec lan python3 /tmp/fromlan 192.0.2.2
sleep 0.4
vppctl show acl-plugin policy
vppctl set acl-plugin interface host-lan input acl 2 del
ip netns exec lan python3 /tmp/fromlan 192.0.2.2
journalctl -t vpp-acl -n 2 -o cat --no-pager
