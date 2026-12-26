set -eu
for x in lan wan;do
  ip link set $x mtu 1500
  ethtool -K $x tx off rx off tso off gso off gro off >/dev/null
  ip netns exec $x ethtool -K eth0 tx off rx off tso off gso off gro off >/dev/null
done
vppctl set interface mtu packet 1500 host-lan
vppctl set interface mtu packet 1500 host-wan
cat >/tmp/server <<'PY'
import socket as s,select
t=s.socket(); u=s.socket(type=s.SOCK_DGRAM)
for x in t,u:x.bind(('0.0.0.0',9080))
t.listen()
while True:
 for x in select.select([t,u],[],[])[0]:
  if x is u:
   b,a=u.recvfrom(128); u.sendto(b'UDP:'+b,a)
  else:
   a,_=t.accept();a.sendall(b'TCP:'+a.recv(128));a.close()
PY
cat >/tmp/test <<'PY'
import socket as s,sys
for src in sys.argv[1:]:
 for p in ['TCP','UDP']:
  with s.socket(type=s.SOCK_STREAM if p=='TCP' else s.SOCK_DGRAM) as a:
   a.settimeout(1)
   a.bind((src,0))
   try:
    a.connect(('198.51.100.1',8443));a.send(b'R16')
    print(src,p,a.recv(128))
   except OSError as e:print(src,p,str(e))
PY
setsid ip netns exec lan python3 /tmp/server >/tmp/err 2>&1 </dev/null &
sleep 1
vppctl nat44 plugin enable sessions 4096
vppctl set interface nat44 in host-lan out host-wan
vppctl nat44 add interface address host-wan
vppctl nat44 forwarding disable
for p in tcp udp;do vppctl nat44 add static mapping $p local 192.0.2.2 9080 external host-wan 8443;done
setsid ip netns exec wan python3 /tmp/server >/tmp/werr 2>&1 </dev/null &
vppctl show nat44 static mappings
vppctl show acl-plugin policy
ip netns exec wan python3 /tmp/test 198.51.100.2
ip netns exec wan python3 /tmp/test 198.51.100.2
