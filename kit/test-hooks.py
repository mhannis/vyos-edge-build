"""Exercise isolated functions from the patched VyOS commands without live devices."""
import ast
import os
import sys
import tempfile
from pathlib import Path


def load(path, name):
    tree = ast.parse((Path(sys.argv[1]) / 'usr/libexec/vyos' / path).read_text())
    tree.body = [node for node in tree.body if isinstance(node, ast.FunctionDef) and node.name == name]
    scope = {'Path': Path}
    exec(compile(tree, path, 'exec'), scope)
    return scope[name]


match = load('conf_mode/vpp_acl.py', 'edge_feed_interface')
cfg = {'input': {'acl_tag': {'10': {'tag_name': 'LABLAN'}}}}
assert match('eth5', cfg) and match('eth6', cfg)
assert not match('eth4', cfg) and not match('eth5', {})
assert not match('eth5', dict(cfg, output=cfg['input']))
copy = load('op_mode/image_installer.py', 'copy_upgrade_config')
with tempfile.TemporaryDirectory() as d:
    src, dst = Path(d) / 'source', Path(d) / 'target'
    db = src / 'vymgr-lab/db'
    db.mkdir(parents=True)
    dst.mkdir()
    (db / 'postmaster.pid').touch()
    try:
        copy(src, dst)
    except RuntimeError:
        pass
    else:
        raise AssertionError('live database')
    (db / 'postmaster.pid').unlink()
    (db / 'state').write_bytes(b'test')
    os.link(db / 'state', db / 'link')
    (db / 'sym').symlink_to('state')
    db.chmod(0o700)
    os.chown(db, 912, 913)
    os.chown(db / 'state', 914, 915)
    copy(src, dst)
    out = dst / 'vymgr-lab/db'
    assert (out.stat().st_uid, out.stat().st_gid, out.stat().st_mode & 0o777) == (912, 913, 0o700)
    st = (out / 'state').stat()
    assert (st.st_uid, st.st_gid) == (914, 915)
    assert st.st_ino == (out / 'link').stat().st_ino
    assert (out / 'sym').readlink() == Path('state')
