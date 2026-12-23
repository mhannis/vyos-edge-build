"""Compile the actual raw builder against RAM-only test fixtures. No device access."""
import json, pathlib, shlex, subprocess, sys, tempfile
P = pathlib.Path
build = P(sys.argv[1]).resolve() / "b2"
entry = next(row for row in json.loads((build/"compile_commands.json").read_text())
             if row["file"].endswith("/qat_sym_pmd_gen1.c"))
src = (build / entry["file"]).read_text()
headers = src[:src.index("static struct rte_cryptodev_capabilities")]
feature = src[src.index("/* Dedicated Edge ESP"):src.index("uint32_t\nqat_sym_dp_enqueue_aead_jobs_gen1(")]
assert "WRITE_CSR" not in feature and "enqueue_done" not in feature
flags = shlex.split(entry["command"].split(" -MD ")[0])
with tempfile.TemporaryDirectory() as tmp:
    test = P(tmp)/"offline.c"
    test.write_text(headers + feature + P(__file__).with_name("test-pmd.inc").read_text())
    exe = P(tmp)/"test"
    subprocess.run(flags + ["-I", (build / entry["file"]).parent, "-UNDEBUG", "-Wno-missing-prototypes", "-o", exe, test], cwd=build, check=True)
    subprocess.run([exe],check=True)
