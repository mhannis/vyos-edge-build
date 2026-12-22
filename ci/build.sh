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
out=$work/output
sudo -n bash "$work/kit/build.sh" "$role" "$inputs/$base" "$out"
sudo -n diff -u "locks/$role.sha256" "$out/results.sha256"
sudo -n bash "$repo/ci/check-image.sh" "$role" "$out"
dest=$work/release
mkdir "$dest"
sudo -n cp "$out"/vyos-*.iso "$out"/build/packages/*.deb "$dest/"
sudo -n cp "$out/results.sha256" "$dest/edge$role.manifest"
cd "$dest"
sha256sum *.iso *.deb *.manifest >"edge$role.sha256"
sha256sum --strict -c "edge$role.sha256"
