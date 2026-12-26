# Candidate NAT44 validation fix

The [source, tests and rationale](https://github.com/mhannis/vyos-1x/tree/9982f71c2818ce5f7f02d5cb6d113863d41831c4/fixes/nat44)
are pinned separately from the R16 release. This step works for both platforms.
It requires Python 3 and a local Git checkout of mhannis/vyos-1x containing the
pinned revision. It does not fetch anything or read router configuration.

Run from the builder checkout with an unpacked, disposable Linux root filesystem.

```sh
python3 fixes/nat44/stage.py "$candidate_root" ../vyos-1x
python3 fixes/nat44/stage.py "$candidate_root" ../vyos-1x --write
```

The first command checks the stock validator, the installed-layout patch and
the compiled candidate source in scratch space. The second updates only the
staging file and prints its checksum. Unknown and already patched inputs fail.
Never point this at a running router.

Keep R16 reproducible. Its default build does not run this step. For a new
release, stage after installing the VyOS packages, include the emitted checksum
in the image integration manifest, refresh the new version's build locks and
qualify the CLI regression, reboot and upgrade paths on both models. This
candidate does not change ACLs, address selection or NAT runtime code.
