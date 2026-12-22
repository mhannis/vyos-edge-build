# Rebuild the R4 Edge 680 image

This private lab remix adds a custom Debian package to the verified official rolling ISO. It is a deterministic image assembly from pinned inputs. The VPP Linux netlink plugin and Go feed client are built from source. The kernel, firmware, initramfs, distribution packages and bootloaders come from the base ISO. This is not a full distribution source rebuild or an upstream VyOS release. The custom ISO is unsigned.

## Inputs

Use a disposable amd64 Ubuntu 24.04 Linux build environment. The lab used Ubuntu under WSL2 with a Linux filesystem, root access for the extraction, package chroot and image stage, 32 GiB of RAM and 32 available hardware threads. A build writes several GiB of work files. The exact host package versions are recorded in tools.txt. Keep the archive and build directory on a native Linux filesystem so file modes, devices, extended attributes and symlinks survive. The script never needs GitHub credentials, a VyOS login or files from a router.

The official [VyOS nightly base](https://github.com/vyos/vyos-nightly-build/releases/tag/2026.12.22-0014-rolling) is a separate input. Use the [published VyOS signing key](https://docs.vyos.io/en/rolling/installation/install.html) and the matching minisig. The build script enforces the base ISO SHA-256 and the bundled source and dependency manifest. These checks do not authenticate this custom bundle.

```sh
set -eu
base="$PWD/vyos-2026.12.22-0014-rolling-generic-amd64.iso"
minisign -Vm "$base" -P RWSIhkR/dkM2DSaBRniv/bbbAf8hmDqdbOEmgXkf1RxRoxzodgKcDyGq
tar xf edge680-r4-build.tar.gz
cd kit
sha256sum -c --quiet inputs.sha256
sudo bash build.sh 680 "$base" /var/tmp/edge680-build-a
sudo bash build.sh 680 "$base" /var/tmp/edge680-build-b
sudo cmp /var/tmp/edge680-build-a/vyos-2026.12.22-0014-rolling-edge680-r4-amd64.iso /var/tmp/edge680-build-b/vyos-2026.12.22-0014-rolling-edge680-r4-amd64.iso
sudo diff -u expected.sha256 /var/tmp/edge680-build-a/results.sha256
```

The two output directories must be new. The script uses no network downloads. It checks the source ISO's internal file list, extracts the target root, checks 10 package versions and 19 file hashes and applies the bundled VyOS patch queue through 0053 and the five local changes in order. It uses VPP 25.10 build -81 development headers, links with the target image's libraries, tests and builds the native feed from vendored sources, and installs vyos-lab-edge-680 4.0-1 through dpkg. It preserves the distribution's original plugin and selects the local binary in the VPP service namespace.

The final stage assigns the private version, writes the package inventory and checksums, fixes build timestamps and derives the GPT identifier from the role and image name. It repacks SquashFS and the hybrid BIOS/UEFI ISO. It verifies every file listed in the final ISO checksum manifest, compares the packed filesystem with the ISO copy and checks both boot catalog entries. The expected ISO SHA-256 is `a68555841b7563242399cb29b53b02105259dee29e30666837ece4aefb5732de`. A new base requires explicit review, new version pins and new tests. Only the 680 target was qualified here.

## Optional isolated smoke tests

```sh
sudo unshare -mnpf --mount-proc bash smoke.sh /var/tmp/edge680-build-a/root
sudo python3 test-live.py /var/tmp/edge680-build-a/vyos-2026.12.22-0014-rolling-edge680-r4-amd64.iso
```

The first test checks plugin loading and four worker threads in a private namespace. It needs CPUs 0 through 4. The second needs KVM and qemu-system-x86_64. It boots with no data disk and no NIC. It stops at a serial login prompt. Neither test can exercise the QAT hardware or prove an upgrade.

## Deployment boundary

This image is for upgrading an existing prepared lab 680. It includes no device identity, list contents, secrets or router configuration. The service expects the box's own /config/native-lab/identity, role and feed data to be migrated with its current VyOS configuration. It assumes the tested PCI topology, existing VPP and IPsec config, 1500 MTU and the lab CPU and hugepage settings. Do not use it for a fresh install or on the hub. Use VyOS image management and preserve the previous image. The pinned systemd units, UIO device binding and ACL refresh strategy still require lab qualification. No normal stock update will automatically rebuild or carry this software.

The refresh runs approximately 110 seconds after boot and every five minutes after completion. Changing VyOS ACL bindings can detach the runtime feed before the next refresh and leave unused copies. Check both attachment and allocated ACL count after such changes. The current build does not implement continuous fail-closed feed enforcement.

