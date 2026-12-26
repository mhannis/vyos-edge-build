set -eu
cd /tmp
python3 - <<'PY'
from testpolicy import *
a=pair()
nat.apply({'remove': True,'effective':a})
v('set interface ip address del host-wan 198.51.100.26/24')
nat.verify(a)
nat.apply(a)
s=v('show nat44 static mappings')
assert s.count('host-wan:8443')==2 and '198.51.100.' not in s
v('set interface ip address host-wan 198.51.100.27/24')
s=v('show nat44 static mappings')
assert s.count('198.51.100.27:8443')==2
assert '198.51.100.27' in v('show nat44 addresses')
print('PASS configuration before first IPv4 address')
PY
ip -n wan route replace default via 198.51.100.27
sed 's/198.51.100.1/198.51.100.27/g' /tmp/test >/tmp/new
ip netns exec wan python3 /tmp/new 198.51.100.2
ip netns exec wan python3 /tmp/new 198.51.100.2
vppctl show version
