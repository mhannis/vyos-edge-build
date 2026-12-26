#!/usr/bin/env python3
"""Test the candidate inside a diskless VyOS live guest. No external network."""
import argparse
from pathlib import Path
import re
import os
import select
import subprocess
import tempfile
import time

parser = argparse.ArgumentParser()
parser.add_argument('iso', type=Path, help='Edge R16 live ISO')
parser.add_argument('test', type=Path, help='test directory from overlay.sh')
parser.add_argument('results', type=Path, help='new local evidence directory')
args = parser.parse_args()
args.results.mkdir()
guest = Path(__file__).resolve().with_name('guest')
files = ['acl_plugin.so', 'nat_plugin.so', 'vpp_acl.py', 'vpp_nat_nat44.py',
         'acl.py', 'nat44.py', 'natcheck.py']
if sorted(p.name for p in args.test.iterdir()) != sorted(files):
    raise SystemExit('unexpected test payload')
if not re.fullmatch(r'vyos-[\d.-]+rolling-edge(3400|680)-r16-amd64\.iso', args.iso.name):
    raise SystemExit('use a verified R16 Edge image')


def wait(pattern, seconds):
    data = b''
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if select.select([proc.stdout], [], [], 1)[0]:
            part = os.read(proc.stdout.fileno(), 8192)
            if not part:
                break
            data += part
            if re.search(pattern, data):
                return data.replace(b'\r', b'').decode(errors='replace')
    raise RuntimeError('Guest did not reach expected serial prompt')


def send(line):
    proc.stdin.write(line.encode() + b'\r')
    proc.stdin.flush()


def expect(n, log):
    checks = {
        1: ['-r16', 'vpp v25.10', 'host-lan', 'host-wan'],
        2: ['TCP:R16', 'UDP:R16', 'external host-wan:8443'],
        3: ['TCP [Errno 111]', 'UDP [Errno 111]', 'rule=20', 'action=tcp-reset',
            'action=icmp-unreachable', 'action=drop'],
        4: ['PASS 6 secondary removals'],
        5: ['action=permit', 'action=drop', 'UDP timed out'],
        6: ['tag=CHECK rule=10', 'tag=CHECK rule=20', 'UDP [Errno 111]'],
        7: ['PASS VyOS mapping delete/restore', 'PASS 6 secondary removals'],
        8: ['TCP [Errno 111]', 'UDP [Errno 111]', 'TCP:R16', 'UDP:R16'],
        9: ['policy:100', 'wan-TCP:R16', 'wan-UDP:R16'],
        10: ['host-wan block 192.0.2.2', 'nat44-source-guard', 'PASS policy detached'],
        11: ['PASS policy detached', '12 NAT44 validation cases passed',
             '198.51.100.26:8443', 'host-lan in'],
        12: ['PASS configuration before first IPv4 address', 'TCP:R16', 'UDP:R16'],
    }
    missing = [s for s in checks[n] if s not in log]
    if n == 8 and not re.search(r' lost [1-9]\d*', log):
        missing.append('rate limit counter')
    if n in (10, 11) and log.count('PASS ') != 10:
        missing.append('ten path controls')
    if n == 6 and log.count('rejected:') != 6:
        missing.append('six rejected configurations')
    if missing or 'Traceback' in log or 'unknown input' in log or 'RC=0' not in log:
        raise RuntimeError(f'Check guest case {n}, missing {missing}')


with tempfile.TemporaryDirectory() as tmp:
    media = Path(tmp) / 'test.iso'
    subprocess.run(['xorriso', '-as', 'mkisofs', '-quiet', '-R', '-V', 'EDGE_TEST',
                    '-o', str(media), str(args.test), str(guest)], check=True)
    proc = subprocess.Popen([
        'qemu-system-x86_64', '-accel', 'kvm', '-cpu', 'host', '-m', '4096',
        '-smp', '4', '-display', 'none', '-serial', 'stdio', '-monitor', 'none',
        '-boot', 'd', '-cdrom', str(args.iso.resolve()),
        '-drive', f'file={media},media=cdrom,readonly=on,format=raw',
        '-nic', 'none', '-no-reboot',
    ], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    try:
        wait(rb'vyos login:', 190)
        send('vyos')
        wait(rb'Password:', 15)
        send('vyos')
        wait(rb'vyos@vyos[^\r\n]{0,90}\$', 45)
        send('bash --norc --noprofile')
        wait(rb'bash-[\d.]+\$', 15)
        send('sudo -n mount -o ro /dev/disk/by-label/EDGE_TEST /mnt')
        wait(rb'bash-[\d.]+\$', 15)
        for n in range(1, 13):
            send(f'sudo -n timeout 85 bash /mnt/{n:02}.sh >/tmp/result 2>&1; '
                 'rc=$?; echo START-CASE; cat /tmp/result; echo RC=$rc; echo END-CASE')
            output = wait(rb'\nEND-CASE\r?\n', 100)
            log = output.split('\nSTART-CASE\n')[-1].split('\nEND-CASE')[0]
            (args.results / f'{n:02}.txt').write_text(log)
            expect(n, log)
            print(f'PASS {n:02}', flush=True)
    finally:
        proc.terminate()
        proc.wait(timeout=10)
