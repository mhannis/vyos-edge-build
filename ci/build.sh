#!/usr/bin/env bash
# Build from source in a fresh, disposable Ubuntu environment.
set -euo pipefail
umask 022
export LC_ALL=C TZ=UTC
case "${1:-}" in 680|3400) role=$1;; *) exit 2;; esac
inputs=$(realpath "${2:?input directory}")
work=$(realpath -m "${3:?new output directory}")
cd "$(dirname "$0")/.."
repo=$PWD
mkdir -m 700 "$work"
base=vyos-2026.12.22-0014-rolling-generic-amd64.iso
version=r16-public
locks=$repo/r16/locks
if [[ -n ${EDGE_R16_OVERLAY:-} ]]; then
  # Optional offline build inputs must never enter a public Actions job.
  [[ ${GITHUB_ACTIONS:-} != true || ${EDGE_PRIVATE_REPOSITORY:-} == true ]] || exit 2
  export EDGE_R16_OVERLAY=$(realpath "$EDGE_R16_OVERLAY")
  locks=$EDGE_R16_OVERLAY
  version=r16
  test -f "$locks/$role.sha256"
fi
echo "Verifying $role $version inputs"
(cd "$inputs"; sha256sum --strict -c "$repo/locks/inputs.sha256")
minisign -Vm "$inputs/$base" -P RWSIhkR/dkM2DSaBRniv/bbbAf8hmDqdbOEmgXkf1RxRoxzodgKcDyGq
cp -r kit "$work/kit"
tar xf "$inputs/deps-r4.tar" -C "$work/kit"
(cd "$work/kit"; sha256sum --strict --quiet -c inputs.sha256; bash "$repo/r16/prepare.sh" "$role")
tar xf "$inputs/toolchain-r4.tar" -C "$work"
(cd "$work/cc-debs"; sha256sum --strict --quiet -c "$repo/locks/compiler.sha256")
mkdir "$work/cc"
for pkg in "$work"/cc-debs/*.deb; do dpkg-deb -x "$pkg" "$work/cc"; done
ln -s usr/lib "$work/cc/lib"
ln -s usr/lib64 "$work/cc/lib64"
source ci/toolchain.sh "$work/cc"
echo "Rebuilding the DPDK driver"
CC=gcc bash driver/rebuild.sh "$work/kit" "$work/pmd"
bash r16/driver.sh "$role" "$work/pmd"
install -m644 "$work/pmd/dpdk_plugin.so" "$work/kit/"
out=$work/output
sudo -n env "PATH=$work/cc/bin:/usr/sbin:/usr/bin:/sbin:/bin" bash "$work/kit/build.sh" "$role" "$inputs/$base" "$out"
sudo -n bash "$repo/ci/check-image.sh" "$role" "$out" "$version"
sudo -n bash -c 'cd "$1"; test "$(wc -l <results.sha256)" = 7; sha256sum --strict -c results.sha256' _ "$out"
if [[ -f "$locks/$role.sha256" ]]; then
  sudo -n diff -u "$locks/$role.sha256" "$out/results.sha256"
else
  echo "::notice::Initial public digest collection. Independent verification pending."
fi
dest=$work/release
mkdir "$dest"
stage() {
  sudo -n install -m 0644 -o "$(id -u)" -g "$(id -g)" "$out/$1" "$dest/$2"
}
iso=vyos-2026.12.22-0014-rolling-edge$role-$version-amd64.iso
stage "$iso" "$iso"
stage results.sha256 "edge$role.manifest"
deb=$(sudo -n awk '/  build\/packages\// { print $2 }' "$out/results.sha256")
[[ $deb == build/packages/vyos-lab-edge-${role}_*_amd64.deb ]]
stage "$deb" "${deb##*/}"
cp "r16/$role.cli" "$dest/tuning.cli"
cd "$dest"
sha256sum *.iso *.deb *.manifest tuning.cli >"edge$role.sha256"
sha256sum --strict -c "edge$role.sha256"
