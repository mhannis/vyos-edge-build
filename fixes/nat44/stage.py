#!/usr/bin/env python3
"""Stage the shared-port fix in an unpacked candidate image, offline."""
import argparse
from hashlib import sha256
from pathlib import Path
import subprocess
import tempfile

SOURCE = '9982f71c2818ce5f7f02d5cb6d113863d41831c4'
PATCH = '1ce387cd8074797e1cb2837182d2ae9cdf9bf445acd0ea247f1670cf87def656'
STOCK = '1cc1abe3d4c5c11086569a96aab0cad923ed88de3d121c5347ee25884f291270'
FIXED = '245d3befde012ebcc41165217a31f2d14d31807467a89e2637dc7c66c63c1459'
REL = Path('usr/libexec/vyos/conf_mode/vpp_nat_nat44.py')


def check(data, digest, label):
    if sha256(data).hexdigest() != digest:
        raise SystemExit(f'Unexpected {label} hash')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('root', type=Path, help='disposable candidate root')
    parser.add_argument('source', type=Path, help='mhannis/vyos-1x checkout')
    parser.add_argument('--write', action='store_true', help='update staging copy')
    args = parser.parse_args()
    root = args.root.resolve(strict=True)
    target = root / REL
    if root == Path('/') or target.resolve(strict=True) != target:
        raise SystemExit('Refusing system root or symlink')
    original = target.read_bytes()
    check(original, STOCK, 'input')
    patch = subprocess.check_output([
        'git', '-C', str(args.source.resolve()), 'show',
        SOURCE + ':fixes/nat44/installed.patch',
    ])
    check(patch, PATCH, 'patch')
    with tempfile.TemporaryDirectory() as scratch:
        test = Path(scratch) / REL
        test.parent.mkdir(parents=True)
        test.write_bytes(original)
        subprocess.run(['git', 'apply', '--whitespace=error', '-'],
                       input=patch, cwd=scratch, check=True)
        candidate = test.read_bytes()
    check(candidate, FIXED, 'output')
    compile(candidate, str(REL), 'exec')
    if args.write:
        if target.stat().st_nlink != 1 or target.read_bytes() != original:
            raise SystemExit('Refusing shared or changed staging file')
        target.write_bytes(candidate)
        check(target.read_bytes(), FIXED, 'staged file')
    print(f'{FIXED}  {REL}')


if __name__ == '__main__':
    main()
