import subprocess as sp,select,time,os,sys
iso=sys.argv[1]
proc=sp.Popen(['qemu-system-x86_64','-accel','kvm','-cpu','host','-m','4096','-smp','4','-display','none','-serial','stdio','-monitor','none','-boot','d','-cdrom',iso,'-nic','none','-no-reboot'],stdout=sp.PIPE,stdin=sp.PIPE,stderr=sp.STDOUT)
log=b''
start=time.monotonic()
try:
 while time.monotonic()-start<210:
  if time.monotonic()-start>80 and b'login:' in log:break
  if select.select([proc.stdout],[],[],2)[0]:
   buf=os.read(proc.stdout.fileno(),8192)
   if not buf:break
   log+=buf
   if b'login:' in log and b'Configuration success' in log:break
   if b'login:' in log and not b'\x00lab-asked' in log:
    log+=b'\x00lab-asked';proc.stdin.write(b'\r');proc.stdin.flush()
   if b'login:' in log and time.monotonic()-start>62:break
  if proc.poll()!=None:break
 print('live boot',round(time.monotonic()-start),'s','bytes',len(log),'custom',b'2026.12.22-0014-rolling-edge680-r8' in log,'login',b'login:' in log,'config success',b'Configuration success' in log)
 import re;print([s[:92] for s in log.decode(errors='replace').splitlines() if re.search(r'Welcome to VyOS|Configuration success|vyos login:|vyos tty|VyOS 2026|Configuration failed',s)][-6:])
 if b'login:' not in log:sys.exit(1)
finally:
 if proc.poll()==None:proc.terminate();proc.wait(timeout=10)

