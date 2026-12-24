# VyOS on Edge 680 and Edge 3400

**R16 hardware results** | [Tuning guide](TUNING.md) | [Download PDF](docs/Edge-R16-Tuning.pdf) | [Six measurements](docs/r16-results.csv) | [Queue calculator](tools/queues.html)

**R16 public preview.** The public workflow builds two unsigned validation images. The hardware tests used a full R16 build with two additional changes under private review. Public CI has no access to them. Do not deploy the preview or use it to reproduce the hardware performance figures. See the [R9 guide](TUNING-R9.md) when reproducing that snapshot. Open the calculator locally to compare R16 queue depths.

R16 build profiles for the Edge 680 (Intel X553 and C3xxx QAT) and Edge 3400 (ConnectX-4 Lx and C62x QAT). Independent downstream work. These are experimental settings for prepared lab routers. There is no official endorsement, hardware qualification or automatic deployment.

| Source | Function |
|---|---|
| [Local VPP patches](kit/src) | IPsec lifetime, policy replacement, worker affinity, initial placement and IPv4 TCP MSS, QAT VF setup |
| [Configuration integration](https://github.com/mhannis/vyos-1x) | Model-specific service profiles and the Go blocklist refresher |
| [Qualification](https://github.com/mhannis/vyos-lab) | Isolated VPP, KVM and XFRM tests |
| [Upstream plan](UPSTREAM.md) | Mapping from experimental changes to maintainable patches, starting with [PR 74](https://github.com/vyos/vyos-vpp-patches/pull/74) |

Start with the [R16 build contract and tuning profiles](r16/README.md). The public workflow reconstructs the two images, verifies them and publishes only digests. The [archived workflow examples](workflow-examples) are disabled here. The base is signed by VyOS. The remixed output is unsigned.

## What is required

- A clean Ubuntu 24.04 amd64 environment with root privileges for image creation. See [tool versions](kit/tools.txt).
- The [official base and matching minisign signature](https://github.com/vyos/vyos-nightly-build/releases/tag/2026.12.22-0014-rolling). Verify against the [VyOS signing key](https://docs.vyos.io/en/rolling/installation/install.html).
- The exact pinned dependencies in [the input manifest](kit/inputs.sha256). These include the FD.io stable/2510 tree, VyOS VPP queue through 0053, compiler, Go vendor tree and development packages matching the official image. The fetch script reconstructs deps-r4.tar and toolchain-r4.tar using public sources. It checks every input including the compiler and sysroot, fails on drift, and checks the signed base. An older nightly or a moving upstream branch can disappear. Keep verified inputs for offline use.

## Reproduce the two images

Use the [Actions workflow](https://github.com/mhannis/vyos-edge-build/actions/workflows/reproduce.yml) manually or on build changes to main. To keep the images locally, run the following commands in a dedicated Ubuntu 24.04 VM with sudo.

```bash
sudo apt-get update
sudo apt-get install -y git curl python3 minisign xorriso squashfs-tools build-essential xz-utils rsync meson ninja-build pkg-config python3-pip
bash tools/fetch-inputs.sh work/base
bash ci/build.sh 680 work/base work/new680
bash ci/build.sh 3400 work/base work/new3400
```

Each output directory must be new. Its release directory contains the unsigned image, package, matching tuning.cli and checksums. The [R16 locks](r16/locks) are distinct from the legacy R9 output pins in locks/. Verify every new base independently.

Existing router identity, role, routing policy and feed snapshots stay outside the image. The release uses unsupported NIC settings and UIO for accelerator VFs without VFIO DMA isolation. Never assume continuous filtering or deploy to a production router on the strength of a successful ISO build.

OpenAI Codex assisted with the code, tests and documentation. Upstream licenses and attribution remain applicable. The patches modify the [VyOS VPP patch queue](https://github.com/vyos/vyos-vpp-patches) and the underlying [FD.io VPP](https://github.com/FDio/vpp) source.

## Inherited QAT checks

R9 fixes partial queue initialization cleanup and separates the validation counter by VF. The [driver notes](driver/README.md) cover the ownership rules, test fixtures and limits.

Read the [driver build and limitations](driver/README.md) first. This profile checks QAT submissions in VPP and the DPDK 25.07 poll mode driver. The original kernel and physical function module remain installed. A service-scoped mount loads the custom DPDK plugin. Verify its digest through the VPP process mount namespace. Use `show edge qat pmd` in vppctl to compare actual validation counts with hardware completions under load. The supported test workload uses single-buffer ESP with AES-256-GCM. This build cannot provide hardware isolation or fix Intel silicon.

The driver build requires Meson, Ninja, pkg-config and Python pip. CI always rebuilds the locked baseline. The hub applies the additional steering changes after the [baseline driver check](driver/plugin.sha256).

## Operational checks

- Run `sudo vppctl show edge ipsec punts` before and after load. Compare IPv4 and IPv6 zero-SPI UDP deltas with the two unknown-tunnel deltas and `show punt stats`. The VPP 25.10 tunnel-input node includes non-ESP markers in its aggregate miss count. A marker alone does not authenticate IKE. Preserve the raw counter, check unexplained deltas and verify delivery independently.
- The image patches the two pinned VyOS commands at assembly. In the prepared LABLAN input-only profile the existing ACL command invokes the compiled Go client in the same apply operation. An initially empty binding gets a temporary dual-stack deny guard. The client validates the base, verifies new pages and switches the full input list together. An invalid feed with no accepted snapshot leaves the guard attached and reports an error. The timer refreshes every five minutes. Check with `sudo /var/lib/native-vpp-r2/lab-feed check` and inspect `/run/qatlab/ipfeed-state.json`. This does not cover traffic before ACL configuration starts, explicit interface removal, other tag layouts or independent API writers.
- Stop services writing to the configuration tree, including the management database, before adding an image. R5 ordinary unencrypted image adds use numeric IDs, physical symlinks, hard links, ACLs and extended attributes with a dry checksum comparison. A live database marker or a nonempty destination aborts the copy. An older running image still uses its own installer. For a first upgrade from R4, use the verified R5 installer from the matching extracted root on the pinned base or independently reconcile the staged metadata before reboot. Check application data, services and boot selection before resuming testing.

The source archive and compiler retain their R4 input names because the base dependencies are unchanged. Public output and package versions are r16-public and 16.0~public1-1. OpenAI Codex assisted with these changes and tests.

## Earlier R6 receive and rekey changes

The original [wan.cli](kit/src/3400/wan.cli) only sets the hub WAN receive depth. Use the complete R16 model examples above for the measured profile. Confirm effective queue counts, descriptors, worker placement and available hugepages before comparing performance.

[Patch 06](kit/src/06-inbound.patch) reconstructs the input list from tracked SAs for the same request ID, interface, protocol and reversed outer endpoints. It excludes expired and retiring SAs, preserves the policy-selected outbound association and enforces the four-input VPP limit. IPIP and policy mode keep their previous handling. [The build test](kit/test-inputs.c) exercises the patched function with synthetic overlapping inputs, missing protection, unrelated SAs and the capacity limit. Use [hardware checks](https://github.com/mhannis/vyos-lab) to validate actual kernel notifications and delivery.
