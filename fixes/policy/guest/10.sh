set -eu
cd /tmp
cat >checkguard.py <<'PY'
from testpolicy import *
a=pair()
b=deepcopy(a)
b['interface']['block_source']='192.0.2.2'
expect(nat,b)
b['interface']['output_feature']=None
b['effective']=a
b['changed_static_rules']=[]
nat.verify(b)
nat.apply(b)
assert 'host-wan block 192.0.2.2' in v('show nat44 source-guard')
assert 'output-feature' in v('show nat44 interfaces')
c=deepcopy(b)
c['effective']=b
nat.apply(c)
assert 'host-wan block 192.0.2.2' in v('show nat44 source-guard')
PY
python3 checkguard.py
vppctl show interface features host-wan|grep -E 'output|nat|guard'
cat >/tmp/paths.py <<'PY'
from subprocess import check_output as run
def v(cmd):
 print(run(['vppctl']+cmd.split(),text=True).strip())
def check(label,via):
 for host,expected in [('192.0.2.2',via),('192.0.2.3','wan')]:
  for _ in range(2):
   ans=run(['ip','netns','exec','lan','python3','/tmp/routecheck',host],text=True)
   if host=='192.0.2.2':assert 'wan-' not in ans,ans
   if not expected:assert ans.count('timed out')==2,ans
   if not expected or all(expected+'-'+p+':R16' in ans for p in ['TCP','UDP']):break
  else:raise AssertionError(ans)
  print('PASS',label,host,expected or 'blocked',flush=True)
check('normal','vpn')
v('set interface state host-vpn down')
check('link lost',None)
v('set interface state host-vpn up')
check('link returned','vpn')
v('abf attach ip4 del policy 100 host-lan')
check('policy detached',None)
v('abf attach ip4 policy 100 host-lan')
check('policy restored','vpn')
PY
python3 /tmp/paths.py
vppctl show errors|grep -E 'source-guard|protected source' ||true
