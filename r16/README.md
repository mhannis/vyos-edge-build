# R16 build contract

The public builder supports both hardware profiles. A normal checkout produces **r16-public** validation images. Two changes remain under private review and are excluded from the public source and jobs. Only the full build has been tested on the three appliances. Do not install the public preview on a live network.

| Item | 680 A and B | 3400 |
|---|---|---|
| CLI reference | [680.cli](680.cli) | [3400.cli](3400.cli) |
| Reserved CPUs and pages | CPUs 8-15, 2048 x 2 MiB | CPUs 4-7, 3072 x 2 MiB |
| VPP | Main plus four workers | Main plus three workers |
| DPDK ports | eth4 WAN, eth5 LAN | eth5 WAN, eth6 LAN |
| Receive queues | Four per port | Three per port |
| WAN and LAN RX depth | 8192 and 4096 | 8192 and 4096 |
| WAN and LAN TX depth | 8192 and default 1024 | 8192 and default 1024 |
| Receive ownership | WAN worker 2, LAN worker 0 | Local peer data selects the path. Verify the installed rules. |

## What the build supplies

- The original locked kit provides the baseline QAT VF integration, guard, async crypto, lifetime and inbound-SA fixes, IPv4 TCP MSS 1398, native feed and installer hooks. The driver is rebuilt from locked source for both models.
- The [profile assembly](prepare.sh) adds directional or per-peer workers, interface parsing, namespace handling, replacement SA and policy handling, and the [QAT readiness check](r15/ready). The [3400 driver step](driver.sh) adds mlx5 steering with port lifecycle handling and runs the control-path test.
- Each public package includes only its own model's tuning example in /usr/share/native-vpp-lab/tuning.cli. It is also copied beside the local ISO. Review the example in the [tuning guide](../TUNING.md). Verify the model, actual interfaces and CPU layout before applying changes. The unsupported NIC option and UIO carry support and isolation risks.
- The examples do not apply themselves. CPU isolation and memory reservation take effect on reboot. Keep the deployment identity, role, routing policy, feed snapshot, authentication material and peer steering inputs in private configuration storage. The installer does not provision them.

## Build boundaries

The [workflow](../.github/workflows/reproduce.yml) uses hosted Ubuntu runners, read-only repository access and no deployment secrets. It accepts no external patch URL or configuration upload. Jobs verify the official base signature and the compiler, source, profile and package data. They unpack the generated ISO, compare its filesystem, check BIOS and UEFI boot records and validate the model-specific contents. A successful build does not test packet forwarding or boot physical hardware.

The original development package URLs have rotated. [Two retained packages](headers/README.md) are checked against their original public hashes. All other downloads are pinned and the build stops on drift. Never update an input digest simply to pass CI.

Public CI prints hashes and retains no installer artifact. Local builds write an unsigned ISO, Debian package, CLI example, build manifest and checksums under the requested work directory. Keep the old [R9 source snapshot](https://github.com/mhannis/vyos-edge-build/tree/044c37b83dc2dcaa7f600e6fa59638e50d284c95) separate when comparing digests.

## Independent rebuilds

The [first public run](https://github.com/mhannis/vyos-edge-build/actions/runs/51683866507) established the [680](locks/680.sha256) and [3400](locks/3400.sha256) reference hashes. Each rebuild now checks the compiled DPDK driver separately and compares all seven release entries. Compare only the matching flavor. Check a local build by running sha256sum -c edge680.sha256 or sha256sum -c edge3400.sha256 from its release directory.

## Restricted inputs

An authorized isolated build can supply a local overlay and its independent model locks. The public workflow explicitly clears this option. A full build must match its existing seven-entry release manifest, including the ISO. It retains the original image and supplies the final tuning example alongside it. Never add overlay files, full build output or deployment configuration to this repository.
