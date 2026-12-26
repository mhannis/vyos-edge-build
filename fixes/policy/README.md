# Edge IPv4 policy candidate

This opt-in directory builds two VPP plugins using the original R16 dependency
locks. The [companion VyOS changes and examples](https://github.com/mhannis/vyos-1x/tree/efe2c32e894e37b3a1fc2aa35a4a94e9af7768cd/fixes/policy)
supply configuration definitions, verification and apply logic. The candidate
does not change the default workflow or any released ISO. Treat it as a test
build. This directory is independent of the earlier standalone NAT44 patch.

## Build and test

Use a Linux host with Git, GCC, Python 3, dpkg-deb, KVM, QEMU and xorriso.
From the builder checkout, point ROOT at a clean disposable R16 filesystem
extracted from the corresponding ISO. DEPS holds the locked vpp.tgz,
upstream.tgz and python3-ply.deb used by the builder. The VyOS checkout must
contain the pinned companion commit. Use a new scratch directory for each run.

```sh
here=fixes/policy
work=$(mktemp -d)
bash "$here/build.sh" "$DEPS" "$ROOT" "$work/build"
bash "$here/overlay.sh" ../vyos-1x "$ROOT" "$work/build/obj" "$work/payload"
python3 "$here/test.py" "$ISO" "$work/payload/test" "$work/results"
```

Use only a verified local Edge R16 live ISO. The runner boots a diskless
guest with no external NIC, creates a read-only second CD and constructs
synthetic AF_PACKET paths in guest memory. **Never execute guest scripts on a
router or the build host.** They intentionally replace disposable guest files.
No host directories are mounted in the guest. Keep per-run output local.

The overlay step checks both the initial and resulting VyOS file hashes and
the original plugin hashes. It emits an overlay directory, a checksum manifest
and a small test payload. It does not install files or repack the image.
Use the full source XML and normal template generation for a release build.

## Behavior and limits

* WAN address records remember their resolved address. Deleting another
  address leaves the active binding intact. Deleting the bound one consults
  the updated interface list. A mapping can wait for the first address.
  Old TCP connections do not survive a change of public address. Test real
  lease acquisition, ACL updates and simultaneous address conflicts separately.
* IPv4 routed input ACLs retain the ordinary deny or permit action. A
  supplementary VPP command enables response and event options by rule
  position with the operator's rule ID. Replacing or deleting the ACL clears
  these options. Reapply on replacement. This uses two control operations.
  During that interval a reject is a silent drop and early events can be missed.
  Established reflected sessions may bypass new rule lookups.
* TCP resets and UDP ICMP port unreachables use VPP's existing nodes.
  Responses are restricted to clients on the primary connected IPv4 subnet
  with prefixes /1 to /30. Fragments, IP options, unsupported protocols,
  chained buffers and malformed transport headers fall back to silent deny.
  Response attempts are bounded to 100 per second per packet thread.
  VPP may additionally throttle ICMP.
* A separate per-thread queue holds 256 header-only events. Admission is
  limited to 100 per second per thread across enabled rules. A VPP process
  sends to local syslog without blocking a worker. Inspect
  `show acl-plugin policy` and `journalctl -t vpp-acl`. The sent counter
  measures local socket acceptance. Suppressed events are counted as lost.
  Syslog retention and forwarding are operator responsibilities.
* Output NAT enables ACL-based forwarding (ABF) to see the original source
  before translation. The optional source guard runs on IPv4 output before
  NAT. It denies a configured host on one outside interface even if the ABF
  policy is detached. A normal post-NAT ACL cannot match the old address.
  The guest tests explicitly enable ABF and install a synthetic route policy.
  This candidate does not provision an ABF path or VPN automatically.

## Regression coverage

Guest cases 01–05 check plugin startup, two simultaneous protocols, positive
and negative firewall controls, address changes and policy replacement.
06–08 exercise VyOS verify/apply, invalid inputs, deleting one mapping,
restoring it, repeat address changes and bounded event handling.
09–12 cover a selected client and an ordinary neighbor on two distinct
routed paths, link failure, policy removal, recovery, another WAN address
change, guard removal, the original 12 validation cases and initial
configuration with an unnumbered outside interface.

These are virtual Ethernet tests. The VPN path is a routed stand-in.
The tests have no physical QAT, DPDK or IPsec. They do not exercise native
CLI parsing, config persistence, reboot, upgrade, multi-worker throughput or
IPv6 protection. The build uses generic x86-64-v2 code without multiarch
dispatch. Qualify with the packaged toolchain and real interfaces before use.

OpenAI Codex assisted with the implementation and tests. FD.io VPP changes
retain the upstream Apache 2.0 license. VyOS changes retain their upstream license.
