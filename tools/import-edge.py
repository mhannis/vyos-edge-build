#!/usr/bin/env python3
"""Compare or import a committed integration snapshot. Never read local router files."""
import argparse, hashlib, re, subprocess
from pathlib import Path
repo=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('source',nargs='?',type=Path,default=repo.parent/'vyos-1x')
parser.add_argument('--write',action='store_true',help='Update only listed snapshot files and their pins')
args=parser.parse_args()
def git(*cmd):
    return subprocess.check_output(['git','-C',str(args.source),*cmd])
rev=git('log','-1','--format=%H','HEAD','--','edge').decode().strip()
pins=repo/'locks'/'sources'
manifest=repo/'kit'/'inputs.sha256'
old=pins.read_text()
previous=old.splitlines()[0].split()[2]
assert re.fullmatch('[0-9a-f]{40}',rev) and re.fullmatch('[0-9a-f]{40}',previous)
approved={'3400/wan.cli','acl.patch','installer.patch','bind.go','go.mod','go.sum','list.go','list_test.go','main.go','vpp.go','qatlab-ipfeed.service','qatlab-ipfeed.timer'}
approved.update(f'{model}/{filename}' for model in ['3400','680'] for filename in ['devices.conf','mss.conf','profile','99-feed-boot.conf','99-native-lab.conf'])
tracked=git('ls-tree','--name-only','-r',rev+':edge').decode().splitlines()
if set(tracked)!=approved:
    raise SystemExit('Review changed integration file set before importing')
changes={}
records=manifest.read_text()
for item in sorted(approved):
    path=repo/'kit'/'src'/item
    value=git('show',rev+':edge/'+item)
    if path.read_bytes()!=value:
        changes[path]=value
    pat=r'^[0-9a-f]{64}  '+re.escape('./src/'+item)+'$'
    records,n=re.subn(pat,hashlib.sha256(value).hexdigest()+'  ./src/'+item,records,flags=re.M)
    if n!=1: raise SystemExit('Missing or duplicate pin for '+item)
print('Integration',rev,'|',len(approved),'tracked files |',len(changes),'changed')
if args.write:
    for path,value in changes.items(): path.write_bytes(value)
    pins.write_text(old.replace(previous,rev,1))
    manifest.write_text(records)
    print('Review the diff, version the change, and requalify both roles before publishing.')
elif changes or records!=manifest.read_text() or previous!=rev:
    raise SystemExit('Integration snapshot differs. Review the upstream diff first.')
