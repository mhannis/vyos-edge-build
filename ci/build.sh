#!/usr/bin/env bash
# Use an isolated, disposable Ubuntu 24.04 environment.
set -euo pipefail
case "${1:-}" in 680|3400) role=$1;; *) exit 2;; esac
cd "$(dirname "$0")/.."
repo=$PWD
inputs=$(realpath "${2:?input directory}")
work=$(realpath -m "${3:?new output directory}")
mkdir -m 700 "$work"
trap 'echo "Build stopped at line $LINENO" >&2' ERR
base=vyos-2026.12.22-0014-rolling-generic-amd64.iso
(cd "$inputs"; sha256sum --strict -c "$repo/locks/inputs.sha256")
minisign -Vm "$inputs/$base" -P RWSIhkR/dkM2DSaBRniv/bbbAf8hmDqdbOEmgXkf1RxRoxzodgKcDyGq
cp -r kit "$work/kit"
tar xf "$inputs/deps-r4.tar" -C "$work/kit"
(cd "$work/kit";sha256sum --strict --quiet -c inputs.sha256)
tar xf "$inputs/toolchain-r4.tar" -C "$work"
(cd "$work/cc-debs"; sha256sum --strict -c "$repo/locks/compiler.sha256")
mkdir "$work/cc"
for pkg in "$work"/cc-debs/*.deb; do dpkg-deb -x "$pkg" "$work/cc"; done
ln -s usr/lib "$work/cc/lib"
ln -s usr/lib64 "$work/cc/lib64"
source ci/toolchain.sh "$work/cc"
gcc --version
# The pinned PMD can also be rebuilt with driver/rebuild.sh.
if [[ -f "$inputs/edge-pmd-r8.so" ]]; then
  cp "$inputs/edge-pmd-r8.so" "$work/kit/dpdk_plugin.so"
elif [[ -f "$repo/driver/edge-pmd-r8.so.xz" ]]; then
  xz -dc "$repo/driver/edge-pmd-r8.so.xz" >"$work/kit/dpdk_plugin.so"
else
  # Use the verified wrapper for CMake and Meson as well as the adapter.
  CC=gcc bash "$repo/driver/rebuild.sh" "$work/kit" "$work/pmd"
  cp "$work/pmd/dpdk_plugin.so" "$work/kit/dpdk_plugin.so"
fi
(cd "$work/kit"; sha256sum --strict -c "$repo/driver/plugin.sha256")
out=$work/output
sudo -n env "PATH=$work/cc/bin:/usr/sbin:/usr/bin:/sbin:/bin" "EDGE_EXPECTED=$repo/locks/$role.sha256" bash "$work/kit/build.sh" "$role" "$inputs/$base" "$out"
sudo -n diff -u "locks/$role.sha256" "$out/results.sha256"
sudo -n bash "$repo/ci/check-image.sh" "$role" "$out"
dest=$work/release
mkdir "$dest"
# The build tree is owned by root and mode 0700. Avoid shell globbing there.
iso=vyos-2026.12.22-0014-rolling-edge$role-r8-amd64.iso
deb=vyos-lab-edge-${role}_8.0-1_amd64.deb
stage() {
  sudo -n install -m 0644 -o "$(id -u)" -g "$(id -g)" "$out/$1" "$dest/$2"
}
stage "$iso" "$iso"
stage "build/packages/$deb" "$deb"
stage results.sha256 "edge$role.manifest"
cd "$dest"
sha256sum *.iso *.deb *.manifest >"edge$role.sha256"
sha256sum --strict -c "edge$role.sha256"
