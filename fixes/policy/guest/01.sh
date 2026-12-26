set -eu
test -e /dev/disk/by-label/EDGE_TEST && mountpoint -q /mnt || exit 1
for f in acl nat;do
 dest=/usr/lib/x86_64-linux-gnu/vpp_plugins/${f}_plugin.so
 cp /mnt/${f}_plugin.so "$dest"
 sha256sum "$dest"
done
set -eu
tail -1 /opt/vyatta/etc/version
mkdir -p /run/vpp
cat >/tmp/v <<'VPP'
unix { nodaemon cli-listen /run/vpp/cli.sock }
cpu { main-core 0 corelist-workers 1 }
plugins {
 plugin default { disable }
 plugin af_packet_plugin.so { enable }
 plugin acl_plugin.so { enable }
 plugin abf_plugin.so { enable }
 plugin nat_plugin.so { enable }
}
VPP
ip netns add lan
ip netns add wan
for x in lan wan;do
 ip link add $x type veth peer name eth0 netns $x
 ip link set $x up
 ip -n $x link set eth0 up
 ip -n $x link set lo up
done
ip -n lan addr add 192.0.2.2/24 dev eth0
ip -n lan route add default via 192.0.2.1
ip -n wan addr add 198.51.100.2/24 dev eth0
ip -n wan addr add 198.51.100.3/24 dev eth0
ip -n wan route add default via 198.51.100.1
setsid /usr/bin/vpp -c /tmp/v </dev/null >/tmp/vlog 2>&1 &
sleep 3
tail -5 /tmp/vlog
vppctl show version
vppctl create host-interface name lan
vppctl create host-interface name wan
vppctl set interface state host-lan up
vppctl set interface state host-wan up
vppctl set interface ip address host-lan 192.0.2.1/24
vppctl set interface ip address host-wan 198.51.100.1/24
vppctl help nat44 add static mapping
vppctl help nat44 plugin
vppctl help set interface nat44
vppctl help set acl-plugin acl
vppctl help set acl-plugin interface
vppctl show interface
