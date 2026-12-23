# Edge QAT request validation

R8 targets the dedicated Edge 680 and 3400 profiles only. Both Intel VF families select Gen2 in DPDK 25.07. The Gen2 symmetric driver reuses the Gen1 raw context setup. VPP calls its single-request enqueue function and publishes the batch with enqueue_done. Linux QAT 4.28.0 manages the physical function. Its kernel message submission routine does not mediate these raw userspace queues.

## Reasons and scope

* Intel QATE-39220 describes a possible platform hang from an invalid DMA address. The plugin checks packet and IV translations against VPP's packet page map. DPDK checks the session descriptor and padded AAD slot against EAL mappings. A tag must immediately follow its payload in the same mapped span.
* Intel QATE-7495 describes malformed requests. The PMD checks queue geometry, capacity and cursor before writing a request. It compares the formatted input, output, cipher, authentication, AAD and tag fields with the checked inputs before advancing the cached cursor. The change preserves the existing cipher, authentication and replay behavior.
* A PMD refusal may occur partway through a group. VPP restores the starting index before marking that unpublished group failed. The next group starts with a fresh raw context. No failed group is resubmitted or sent in plaintext.
* The earlier VPP guard checks pool boundaries and the single-buffer ESP layout before queueing. It covers async AES-256-GCM with 8 or 12 bytes of AAD and a 16-byte tag. The lab PMD restricts the Gen1/2 single AEAD path to this GCM layout. Chained frames or other workloads can be refused. The image includes the ixgbe and mlx5 NIC drivers for these profiles. It is unsuitable as a general DPDK replacement.

The checks assume trusted VPP, EAL, memory maps and exclusive local VF ownership. They cannot contain a malicious direct writer, pin mappings against all races, guarantee DMA isolation or recover a hung platform. Other submission paths, guests and shared accelerators remain outside scope. Leave the Linux VFIO denylist intact. No QAT firmware or kernel module changes are included.

## Verify

Use `sudo vppctl show edge qat guard` and `sudo vppctl show edge qat pmd`. Require guard-active and raw-api equal to one. Compare accepted-packets and validated before and after protected traffic. A validated descriptor has passed the PMD checks. Confirm completion separately using hardware request and response deltas. Investigate any change in rejection counters, errors, replay, missing protected traffic or service restarts.

## Build

The builder checks [the plugin hash](plugin.sha256) before installing. On Ubuntu 24.04 amd64 use GCC 13.3, GNU binutils 2.42, Meson 1.3.2, Ninja, Python 3 with pip, pkg-config, curl, xz and git. Run `bash driver/rebuild.sh /path/to/kit-with-verified-deps /new/build/directory` after unpacking the locked dependencies. The script checks the hashes for DPDK 25.07, rdma-core 58.0, CMake and Debian development packages before use. An offline EDGE_DRIVER_CACHE can supply the files listed in sources.sha256. Keep source inputs archived since mirrors can retire packages. Run `python3 driver/test-pmd.py /path/to/completed/build` for the RAM-only test. This test never opens a device or publishes descriptors.

The [Intel hardware 1.7 release notes](https://cdrdv2-public.intel.com/710057/336211_Intel%20QAT%20--%20CE%20RN_rev037.pdf) describe both errata. Changes to DPDK are under BSD-3-Clause and the VPP adapter changes are under Apache-2.0. Original project licenses and notices apply. OpenAI Codex assisted with the changes and validation.

### Matching the R8 reference compiler

The [public image builder](../ci/build.sh) installs the [locked toolchain](../locks/compiler.sha256) before the driver build. It uses GCC 13.3.0-6ubuntu2~24.04.2 and binutils 2.42-4ubuntu2.12. An earlier hosted build with a different Ubuntu GCC revision passed the RAM test but failed the plugin digest. Treat a digest mismatch as a failed reproduction. The compiler version is embedded in the ELF comment section and other sections may also vary. The build keeps the original plugin and ISO digests.

For a separate driver rebuild, after preparing and verifying the compiler directory as in the image builder, run these commands from the repository root in a clean shell.

```bash
source ci/toolchain.sh /path/to/prepared/cc
CC=gcc bash driver/rebuild.sh /path/to/kit-with-verified-deps /new/build/directory
```

A local source rebuild with this toolchain produced the exact plugin tested on both models. Independent hosted source reproduction is pending.
