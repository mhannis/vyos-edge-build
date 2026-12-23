# Upstream patches and platform qualification

The hardware under test is the Edge 680 with Intel X553 and C3xxx QAT, and the Edge 3400 with ConnectX-4 Lx and C62x QAT. Model names and measured results can be discussed in public contributions. Device identities, credentials, actual routing or security policy and operational logs stay outside source control. Report results with the relevant kernel, VPP and firmware environment. These tests do not establish vendor support.

| Change in this build | Upstream destination | Remaining work |
|---|---|---|
| 01 lifetime accounting | [vyos-vpp-patches PR 74](https://github.com/vyos/vyos-vpp-patches/pull/74) | Await review. The published version moves the guard and revises comments. Retire the lab patch only after verifying that the new package includes the correction. |
| 02 child replacement | [VPP patch queue](https://github.com/vyos/vyos-vpp-patches) | Isolate policy overlap and cleanup, distinguish zero-SPI UDP punts from unknown tunnels, check resync, simultaneous rekey, IPv6 and wildcard selectors. |
| 03 worker inheritance | VPP patch queue | Test renewal independently of automatic initial placement, with and without existing worker assignment. |
| 04 worker placement and IPv4 MSS | VPP patch queue and [vyos-1x](https://github.com/vyos/vyos-1x) | Separate placement from MSS. Make both optional with validation, config export and runtime tests. |
| 05 QAT initialization | VPP patch queue and vyos-1x | Propose explicit VF ownership, lifecycle, safe defaults and device support checks. Model-specific PCI addresses and UIO binding must not become global defaults. |
| 06 inbound association replacement | VPP patch queue | Exercise policy recreation with overlapping inbound SAs and simultaneous lifetime edits. Expand coverage for other tunnel configurations. |
| Native Go IP filtering | vyos-1x and possibly a separate package | Generalize guarded first binding and same-policy updates to explicit configuration. Test removals and unrelated writers. Cover base policy and both address families during updates. |
| Image configuration copy | vyos-1x image installer | Qualify numeric ownership and metadata checks with general workloads, encrypted storage and rollback. |
| Punt accounting | FD.io VPP and VyOS monitoring | Split the aggregate node statistic at source after upstream review. R5 exposes existing per-reason counters separately. |
| Packaging | [vyos-build](https://github.com/vyos/vyos-build) if needed | Validate reusable package and build changes with maintainers. Keep lab-specific ISO assembly separate. |

The current downstream package installs systemd drop-ins. No new native VyOS configuration nodes have been submitted. For [vyos-1x](https://github.com/vyos/vyos-1x/tree/rolling), start with interface-definitions/vpp.xml.in and data/templates/vpp, then add validators and booted smoketests. For [vyos-build](https://github.com/vyos/vyos-build/tree/rolling/scripts/package-build/vpp), review package.toml and the VPP package script. Port focused changes onto current upstream branches with real task IDs and AI disclosure. The downstream repositories have independent histories and cannot be used directly as fork branches.

## Upgrading a pin

1. Compare the latest signed nightly and VPP queue with locks/sources. Confirm the official signature and inspect the pinned package versions, API CRCs, kernel, drivers and library ABI.
2. Rebase changes individually, dropping fixes already shipped after re-running their regression tests. Never accept an image by only changing its expected digest.
3. Rebuild the dependency archive, refresh the source and input hashes, and version the package and custom image. Update profile checks, release file names, and the base and output locks together. Use a new input tag to preserve the archived R4 dependencies.
4. Build each model twice in clean directories, compare the results, then verify the plugin, VM boot and physical hardware. A successful hosted build only confirms the content and reference hashes. Keep the prior working boot image.

## R8 follow-up

The two [DPDK and VPP changes](driver/README.md) are scoped to trusted single-buffer ESP in the isolated profiles. Separate PMD queue and request checks from the VPP mapping adapter before proposing general changes. Preserve non-Edge consumers, multi-segment operations, performance and supported suites. Include the offline descriptor checks, partial enqueue tests and hardware completion evidence. The VFIO denylist stays in place.

## R9 follow-up

Submit DPDK queue allocation cleanup separately from the Edge-specific validation counters. The [lifecycle fixtures](driver/test-queue.py) check creation failures, borrowed resources and the setup callback. The [Intel Linux transport candidate](review/qat-4.28) is independent work for the external driver source. It is excluded from the ISO, requires kernel qualification and has not been sent upstream.

## Current driver review

The [DPDK series](review/dpdk-qat) targets queue setup on the development tree. Keep Edge-only admission checks and statistics out of the initial ownership patch. The [current mainline Linux transport](https://github.com/torvalds/linux/blob/master/drivers/crypto/intel/qat/qat_common/adf_transport.c) already unwinds completed banks. The separate 4.28.0 fix targets Intel's external package. Confirm the current vendor release and coordinate through [Intel QAT support](https://intel.github.io/quickassist/qat_general/contact.html).

The [VPP raw path](https://github.com/FDio/vpp/blob/master/src/plugins/dpdk/cryptodev/cryptodev_raw_data_path.c) now uses different queue structures. Reproduce mid-batch refusal in the current code and verify both error paths, context reset and subsequent completion before proposing a fix through [FD.io Gerrit](https://docs.fd.io/vpp/25.10/contributing/gitreview.html). Do not transplant the downstream hunk directly. For VyOS, track the first packages containing each accepted change and remove the corresponding downstream patch only after the [tuning and regression checks](TUNING.md) pass.
