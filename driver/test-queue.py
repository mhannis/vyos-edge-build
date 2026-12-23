# SPDX-License-Identifier: BSD-3-Clause
"""Exercise the built DPDK queue setup source against memory-only resource fixtures."""
import json
from pathlib import Path
import shlex
import subprocess
import sys
from tempfile import TemporaryDirectory

build = Path(sys.argv[1]).resolve() / "b2"
entry = next(row for row in json.loads((build / "compile_commands.json").read_text())
             if row["file"].endswith("/qat_qp.c"))
source = (build / entry["file"]).read_text()
headers = source[:source.index("#ifdef BUILD_QAT_SYM\n/* Cipher-CRC")]
setup = source[source.index("static int qat_qp_check_queue_alignment"):
               source.index("int\nqat_qp_release(")]
sizes = source[source.index("static int\nqat_qp_check_queue_alignment("):]
sizes = sizes[:sizes.index("static inline uint32_t")]
fixture = Path(__file__).with_name("test-queue.inc").read_text()
assert "WRITE_CSR" not in setup + sizes and "READ_CSR" not in setup + sizes
flags = shlex.split(entry["command"].split(" -MD ")[0])
with TemporaryDirectory() as tmp:
    case = Path(tmp) / "queue.c"
    case.write_text(headers + fixture.replace("/* SETUP */", setup + sizes))
    exe = Path(tmp) / "test"
    subprocess.run(flags + ["-I", (build / entry["file"]).parent, "-UNDEBUG",
                           "-Wno-unused-function", "-Wno-unused-parameter", "-Wno-missing-prototypes",
                           "-o", exe, case], cwd=build, check=True)
    subprocess.run([exe], check=True)
