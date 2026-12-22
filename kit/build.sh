#!/bin/bash
set -euo pipefail
export TZ=UTC LC_ALL=C
umask 022
test "$EUID" = 0 || { echo 'Run in a dedicated Linux build environment as root for SquashFS ownership and chroot' >&2;exit 1; }
export kit=$(cd "$(dirname "$0")" && pwd)
export role=${1:?choose 680 or 3400}
case "$role" in 680|3400) ;; *) exit 2;; esac
export base=$(realpath "${2:?pass verified official 2026.12.22-0014 ISO}")
out=${3:?specify a new Linux directory}
mkdir -m 0700 "$out"
cd "$out"
export target=$PWD/root
echo "e34222663322ebfc8ba35de7c40a4288cf0b36d4712c9e6b68615f0952576198  $base" |sha256sum --strict -c -
(cd "$kit";sha256sum --strict --quiet -c inputs.sha256)
xorriso -osirrox on -indev "$base" -extract / tree >extract.log 2>&1
(cd tree;sha256sum --strict --quiet -c sha256sum.txt)
unsquashfs -processors 8 -no-progress -d root tree/live/filesystem.squashfs >unpack.log
bash "$kit/meta/check-root.sh" root
bash "$kit/compile.sh" >compile.log 2>&1 || { tail -15 compile.log;exit 1; }
(cd build; bash "$kit/deb.sh")
if [[ -n ${EDGE_EXPECTED:-} ]];then
  grep '  build/' "$EDGE_EXPECTED" | sha256sum --strict -c -
fi
echo 'Compressing and verifying the bootable filesystem'
bash "$kit/author.sh"

