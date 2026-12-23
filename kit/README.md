# R9 build kit

Use the repository [build guide](../README.md) and `ci/build.sh` to extract the locked dependencies, select the pinned toolchain and compare both role-specific [manifests](../locks). Work in a dedicated Ubuntu 24.04 amd64 build environment with rsync. The signed nightly provides the kernel and base packages. Custom images are unsigned. Changes in the two VyOS CLI entry points are pinned and applied during image assembly. Installing the Debian package alone does not install these changes.

Run the isolated plugin check in a disposable VM after building.

```sh
sudo unshare -mnpf --mount-proc bash kit/smoke.sh work/new680/output/root
sudo python3 kit/test-live.py work/new680/release/*.iso
```

The second test uses KVM with no network interfaces and no data disks. The [qualification repository](https://github.com/mhannis/vyos-lab) includes the guarded feed and policy edit tests. Verify QAT activity on the prepared hardware. The local expected.sha256 mirrors the 680 reference for compatibility. Use the model-specific locks for release checks.
