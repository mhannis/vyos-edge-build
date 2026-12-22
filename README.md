# VyOS on Edge 680 and Edge 3400

Source snapshot of the R4 lab builds for the Edge 680 (Intel X553 and C3xxx QAT) and Edge 3400 (ConnectX-4 Lx and C62x QAT). Independent downstream work. These are experimental settings for prepared lab routers. There is no official endorsement, hardware qualification or automatic deployment.

| Source | Function |
|---|---|
| [Local VPP patches](kit/src) | IPsec lifetime, policy replacement, worker affinity, initial placement and IPv4 TCP MSS, QAT VF setup |
| [Configuration integration](https://github.com/mhannis/vyos-1x) | Model-specific service profiles and the Go blocklist refresher |
| [Qualification](https://github.com/mhannis/vyos-lab) | Isolated VPP, KVM and XFRM tests |
| [Upstream plan](UPSTREAM.md) | Mapping from experimental changes to maintainable patches, starting with [PR 74](https://github.com/vyos/vyos-vpp-patches/pull/74) |

The source is shared separately from the private build and binary archive. The two [workflow examples](workflow-examples) are disabled here. They show how the private build runs one job per target, verifies the model-specific package and hash manifests, then publishes the pair together. The R4 image is a remix of a signed official base. The result is unsigned. No ISO, firmware, vendor archive or lab inventory is hosted in this repository.

## What is required

- A clean Ubuntu 24.04 amd64 environment with root privileges for image creation. See [tool versions](kit/tools.txt).
- The [official base and matching minisign signature](https://github.com/vyos/vyos-nightly-build/releases/tag/2026.12.22-0014-rolling). Verify against the [VyOS signing key](https://docs.vyos.io/en/rolling/installation/install.html).
- The exact pinned dependencies in [the input manifest](kit/inputs.sha256). These include the FD.io stable/2510 tree, VyOS VPP queue through 0053, compiler, Go vendor tree and development packages matching the official image. The fetch script reconstructs deps-r4.tar and toolchain-r4.tar using public sources. It checks every input including the compiler and sysroot, fails on drift, and checks the signed base. An older nightly or a moving upstream branch can disappear. Keep verified inputs for offline use.

## Reproduce the two images

Use the [manual Actions workflow](https://github.com/mhannis/vyos-edge-build/actions/workflows/reproduce.yml) or the following commands in a dedicated Ubuntu 24.04 VM with sudo. The workflow uses public inputs only and records digests. It never uploads the resulting images.

```bash
sudo apt-get update
sudo apt-get install -y git curl python3 minisign xorriso squashfs-tools build-essential xz-utils
bash tools/fetch-inputs.sh work/base
bash ci/build.sh 680 work/base work/new680
bash ci/build.sh 3400 work/base work/new3400
```

Each output directory must be new. The ISO, Debian package and checksums will be in its release subdirectory. The [reference hashes](locks) cover both packages, plugin, feed executable, SquashFS and both final ISOs. A different rolling build requires requalification.

Existing router identity, role, routing policy and feed snapshots stay outside the image. The release uses unsupported NIC settings and UIO for accelerator VFs without VFIO DMA isolation. The extra ACL pages attach after a delay and can detach during policy edits. Never assume continuous filtering or deploy to a production router on the strength of a successful ISO build.

OpenAI Codex assisted with the code, tests and documentation. Upstream licenses and attribution remain applicable. The patches modify the [VyOS VPP patch queue](https://github.com/vyos/vyos-vpp-patches) and the underlying [FD.io VPP](https://github.com/FDio/vpp) source.
