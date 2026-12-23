# SPDX-License-Identifier: BSD-3-Clause
"""Run the Intel transport initialization path in a temporary userspace fixture."""
from hashlib import sha256
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory
import sys

here = Path(__file__).resolve().parent
target = Path("quickassist/qat/drivers/crypto/qat/qat_common/adf_transport.c")
raw = (Path(sys.argv[1]) / target).read_bytes()
assert sha256(raw).hexdigest() == "3d62446a0a930b40f1ca3adb028a43422ae9bfb2785bf82a0c8c5118e27bff02"
with TemporaryDirectory() as folder:
    tmp = Path(folder)
    src = tmp / target
    src.parent.mkdir(parents=True)
    src.write_bytes(raw)
    run(["git", "apply", here / "transport.patch"], cwd=tmp, check=True)
    code = src.read_text()
    block = code[code.index("static int adf_init_bank("):code.index("EXPORT_SYMBOL_GPL(adf_cleanup_etr_data);")]
    case = tmp / "transport.c"
    case.write_text((here / "fixture.inc").read_text().replace("/* TRANSPORT */", block))
    run(["gcc", "-std=gnu11", "-Wall", "-Werror", "-O1", "-g", "-no-pie",
         "-fno-omit-frame-pointer", "-fsanitize=address,undefined", "-fno-sanitize-recover=all",
         case, "-o", tmp / "fixture"], check=True)
    run([tmp / "fixture"], check=True)
