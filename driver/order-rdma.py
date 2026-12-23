"""Reproduce R9 link order independently of rdma-core 58's os.listdir order."""
from pathlib import Path
import hashlib
import subprocess
import sys
import tempfile

root = Path(sys.argv[1]).resolve()
manifest = Path(__file__).with_name('rdma-order.txt')
for row in manifest.read_text(encoding='ascii').splitlines():
    name, expected, *order = row.split()
    archive = root / name
    actual = subprocess.check_output(['ar', 't', archive], text=True).splitlines()
    if (not order or len(set(order)) != len(order) or sorted(actual) != sorted(order)
            or any(Path(s).name != s or not s.endswith('.o') for s in order)):
        sys.exit(f'{name}: changed, missing or duplicate archive members')
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        subprocess.run(['ar', 'x', archive], cwd=tmp, check=True)
        result = Path(tmp) / name
        subprocess.run(['ar', 'rcsD', result, *order], cwd=tmp, check=True)
        digest = hashlib.sha256(result.read_bytes()).hexdigest()
        if digest != expected:
            sys.exit(f'{name}: ordered archive differs from R9 ({digest})')
        result.replace(archive)
        print(f'{name}: {len(order)} ordered members, R9 digest verified')
