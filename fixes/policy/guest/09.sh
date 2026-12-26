set -eu
vppctl show plugins |grep -E 'abf|acl|nat_plugin'
ip netns add vpn
ip link add vpn type veth peer name eth0 netns vpn
ip link set vpn up
ip -n vpn link set eth0 up
ip -n vpn link set lo up
ip -n vpn addr add 203.0.113.2/24 dev eth0
ip -n vpn route add default via 203.0.113.1
ip -n lan addr add 192.0.2.3/24 dev eth0
ip netns exec vpn ethtool -K eth0 tx off >/dev/null
ethtool -K vpn tx off >/dev/null
vppctl create host-interface name vpn
vppctl set interface state host-vpn up
vppctl set interface ip address host-vpn 203.0.113.1/24
for n in wan vpn;do
 ip -n $n addr add 203.0.113.200/32 dev lo
 sed "s/9080/9077/g;s/TCP:/$n-TCP:/g;s/UDP:/$n-UDP:/g" /tmp/server >/tmp/$n-echo
 setsid ip netns exec $n python3 /tmp/$n-echo >/tmp/$n-log 2>&1 </dev/null &
done
sleep 1
vppctl ip route add 203.0.113.200/32 via 198.51.100.2 host-wan
sed 's/198.51.100.2/203.0.113.200/g;s/9080/9077/g' /tmp/fromlan >/tmp/which
set -eu
for n in wan vpn;do
 sed -e "s/0.0.0.0/203.0.113.200/g" -e "s/9077/9078/g" /tmp/$n-echo >/tmp/$n-bound
 setsid ip netns exec $n python3 /tmp/$n-bound >/tmp/$n-b-log 2>&1 </dev/null &
done
sleep 1
sed 's/9077/9078/g' /tmp/which >/tmp/routecheck
vppctl set acl-plugin acl index 0 permit src 192.0.2.2/32 dst 203.0.113.200/32
vppctl abf policy add id 100 acl 0 via 203.0.113.2 host-vpn
vppctl abf attach ip4 policy 100 host-lan
vppctl show abf attach host-lan
ip netns exec lan python3 /tmp/routecheck 192.0.2.2 192.0.2.3
