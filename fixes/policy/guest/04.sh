set -eu
vppctl set acl-plugin interface host-lan input acl 0 del
cat >/tmp/move.py <<'PY'
from subprocess import check_output as run
import re
def cmd(*args):
 return run(args,text=True).strip()
def v(*args):
 return cmd('vppctl',*args)
def ip(i):return '198.51.100.'+str(i)
def change(n,delete=False):
 args=['set','interface','ip','address']+(['del'] if delete else [])+['host-wan',ip(n)+'/24']
 assert v(*args)=='',args
def check(n):
 pool=v('show','nat44','addresses')
 maps=v('show','nat44','static','mappings')
 assert re.findall(r'198\.51\.100\.\d+',pool)==([ip(n)] if n else []),pool
 assert re.findall(r'198\.51\.100\.\d+',maps)==([ip(n)]*2 if n else []),maps
 assert maps.count('external host-wan:8443')==2,maps
 if not n:return
 assert all(proto+' local 192.0.2.2:9080 external '+ip(n)+':8443' in maps for proto in ('TCP','UDP')),maps
 cmd('ip','-n','wan','route','replace','default','via',ip(n))
 open('/tmp/now','w').write(open('/tmp/test').read().replace(ip(1),ip(n)))
 for ns,client,src in [('wan','now',ip(2)),('lan','fromlan','192.0.2.2')]:
  for _ in range(2):
   result=cmd('ip','netns','exec',ns,'python3','/tmp/'+client,src)
   if 'TCP:R16' in result and 'UDP:R16' in result: break
  else: raise RuntimeError(result)
 print('PASS dual protocol inbound/outbound',ip(n),flush=True)
n=1
check(n)
for k in range(10,16):
 change(k)
 check(n)
 change(k, True)
 check(n)
 if k%2==0:
  change(k)
  change(n,True)
 else:
  change(n,True)
  check(None)
  change(k)
 n=k
 check(n)
print('PASS 6 secondary removals, 3 add-first, 3 delete-first')
PY
python3 /tmp/move.py
vppctl show nat44 static mappings
vppctl show nat44 addresses
tail -5 /tmp/vlog
