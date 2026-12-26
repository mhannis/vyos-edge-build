set -eu
cd /tmp
vppctl set interface ip address host-wan 198.51.100.26/24
vppctl set interface ip address del host-wan 198.51.100.25/24
ip -n wan route replace default via 198.51.100.26
vppctl ip route add 203.0.113.200/32 via 198.51.100.2 host-wan
vppctl show nat44 static mappings
vppctl show nat44 addresses
python3 /tmp/paths.py
python3 - <<'PY'
from testpolicy import *
a=pair()
a['interface'].update(output_feature=None,block_source='192.0.2.2')
a['changed_static_rules']=[]
b=deepcopy(a)
b['effective']=a
del b['interface']['block_source']
nat.verify(b)
nat.apply(b)
assert 'block' not in v('show nat44 source-guard')
s=v('show nat44 static mappings')
assert s.count('198.51.100.26:8443')==2
v('abf attach ip4 del policy 100 host-lan')
PY
ip netns exec lan python3 /tmp/routecheck 192.0.2.2 192.0.2.3
sed 's/198.51.100.1/198.51.100.26/g' /tmp/test >/tmp/new
ip netns exec wan python3 /tmp/new 198.51.100.2
ip netns exec wan python3 /tmp/new 198.51.100.2
python3 - <<'PY'
from testpolicy import *
a=pair()
a['interface']['output_feature']=None
b=pair()
b['effective']=a
b['changed_static_rules']=[]
nat.verify(b)
nat.apply(b)
assert 'output-feature' not in v('show nat44 interfaces')
PY
ip netns exec wan python3 /tmp/new 198.51.100.2
python3 /tmp/natcheck.py /tmp/vpp_nat_nat44.py
