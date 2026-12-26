set -eu
cp /mnt/vpp_*.py /mnt/natcheck.py /tmp/
cp /mnt/nat44.py /usr/lib/python3/dist-packages/vyos/vpp/nat/nat44.py
cp /mnt/acl.py /usr/lib/python3/dist-packages/vyos/vpp/acl/acl.py
set -eu
cd /tmp
cat >/tmp/testpolicy.py <<'PY'
from copy import deepcopy
import subprocess
import vpp_acl as acl
import vpp_nat_nat44 as nat
from natcheck import *
def v(cmd):
 s=subprocess.check_output(['vppctl']+cmd.split(),text=True)
 print(s)
 return s
def expect(mod,c):
 try:mod.verify(c)
 except mod.ConfigError as e:print('rejected:',str(e)[:95])
 else:raise Exception('accepted invalid config')
def pair():
 a=config(mapping('tcp'),mapping('udp'))
 a['vpp_ifaces']=['host-wan','host-lan']
 a['address_pool']={'translation':{'interface':['host-wan']}}
 for r in a['static']['rule'].values():
  r['external']={'interface':'host-wan','port':'8443'}
 return a
def firewall():
 rules={'10':dict(action='permit-reflect',source={'prefix':'192.0.2.2/32'},destination={'prefix':'198.51.100.2/32','port':'9080'},protocol='tcp',log=None),
 '20':dict(action='reject',source={'prefix':'0.0.0.0/0'},destination={'prefix':'0.0.0.0/0'},protocol='all',log=None)}
 return {'ip':{'tag_name':{'CHECK':{'rule':rules}},'interface':{'host-lan':{'input':{'acl_tag':{'1':{'tag_name':'CHECK'}}}}}},'vpp_ifaces':['host-lan','host-wan']}
if __name__=='__main__':
 for bad in [dict(interface='host-wan',address='198.51.100.15'),dict(interface='host-lan'),{},dict(address='198.51.100.15')]:
  a=pair()
  a['static']['rule'][2]['external']=dict(bad,port='8443')
  a['static']['rule'][2]['protocol']='tcp'
  expect(nat,a)
 a=pair()
 nat.verify(a)
 nat.apply(a)
 assert 'external host-wan:8443' in v('show nat44 static mappings')
 c=firewall()
 a=deepcopy(c)
 a['ip']['interface']['host-lan']['output']=a['ip']['interface']['host-lan'].pop('input')
 expect(acl,a)
 a=deepcopy(c)
 r=a['ip']['tag_name']['CHECK']['rule']['20']
 r['source']=r['destination']=dict(prefix='::/0')
 expect(acl,a)
 acl.verify(c)
 acl.apply(c)
 assert 'id 20 reject 1 log 1' in v('show acl-plugin policy')
PY
python3 testpolicy.py
ip netns exec lan python3 /tmp/fromlan 192.0.2.2
sleep 1
journalctl -t vpp-acl -n 4 -o cat --no-pager
