"""Report drift in public inputs. No downloads of executable code or writes to repos."""
import json
import os
from pathlib import Path
import re
import urllib.request

def public(path):
    req=urllib.request.Request('https://api.github.com/repos/vyos/'+path)
    if os.getenv('GH_TOKEN'):
        req.add_unredirected_header('Authorization','Bearer '+os.environ['GH_TOKEN'])
    with urllib.request.urlopen(req,timeout=30) as page:
        return json.load(page)

root=Path(__file__).resolve().parents[1]
pins={name:rev for name,slug,rev in (row.split() for row in (root/'locks/sources').read_text().splitlines())}
latest=next(r['tag_name'] for r in public('vyos-nightly-build/releases?per_page=12')
            if not r['draft'] and re.fullmatch(r'[0-9.]+-\d+-rolling',r['tag_name'])
            and any(a['name'].endswith('generic-amd64.iso.minisig') for a in r['assets']))
queue=public('vyos-vpp-patches/commits/rolling')['sha']
fix=public('vyos-vpp-patches/pulls/74')
assert re.fullmatch('[0-9a-f]{40}',queue)
status='merged' if fix['merged'] else fix['state']
assert status in ('merged','open','closed')
lines=['## Edge upstream check','','| Input | Pinned | Current |','|---|---|---|',
       f"| Signed nightly candidate | {pins['base']} | {latest} |",
       f"| VPP queue | {pins['queue'][:12]} | {queue[:12]} |",'',
       f'[IPsec lifetime PR 74](https://github.com/vyos/vyos-vpp-patches/pull/74) is **{status}**.']
if fix['merged']:
    lines.append('Confirm that the new base includes the upstream change before retiring local patch 01.')
if (latest,queue)!=(pins['base'],pins['queue']):
    lines.append('Inputs changed. Review dependencies and requalify both targets before updating locks.')
else:
    lines.append('The tracked base and patch queue are current.')
lines.append('This report checks published metadata only. It never changes a pin, builds or deploys software.')
print(*lines,sep='\n')
if 'GITHUB_STEP_SUMMARY' in os.environ:
    with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as f:print(*lines,sep='\n',file=f)
