set -eu
cd /tmp
python3 - <<'PY'
from testpolicy import *
c=firewall()
acl.apply(c)
d=deepcopy(c)
d['ip']['tag_name']['CHECK']['rule']['20']['action']='deny'
del d['ip']['tag_name']['CHECK']['rule']['20']['log']
acl.verify(d)
acl.apply(d)
assert 'id 20' not in v('show acl-plugin policy')
v('set acl-plugin interface host-lan input acl 1 del')
a=pair()
b=pair()
del b['static']['rule'][1]
b['effective']=a
b['changed_static_rules']=[1]
nat.verify(b)
nat.apply(b)
s=v('show nat44 static mappings')
assert 'TCP local' not in s and s.count('UDP local')==2
a=pair()
a['effective']=b
a['changed_static_rules']=[1]
nat.apply(a)
s=v('show nat44 static mappings')
assert s.count('TCP local')==2 and s.count('UDP local')==2
print('PASS VyOS mapping delete/restore and clearing ACL metadata')
PY
sed 's/^n=1$/n=15/;s/range(10,16)/range(20,26)/' /tmp/move.py >/tmp/move2.py
python3 /tmp/move2.py
vppctl show nat44 addresses
vppctl show acl-plugin policy
