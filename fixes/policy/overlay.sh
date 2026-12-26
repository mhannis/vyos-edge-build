#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Produce a standalone image overlay and a disposable VM test payload.
set -euo pipefail
export LC_ALL=C
source_repo=$(realpath -e "${1:?mhannis/vyos-1x checkout}")
root=$(realpath -e "${2:?unpacked Edge R16 filesystem}")
obj=$(realpath -e "${3:?candidate obj directory}")
out=$(realpath -m "${4:?new output directory}")
rev=efe2c32e894e37b3a1fc2aa35a4a94e9af7768cd
[[ "$root" != / && "$out/" != "$root/"* ]]
mkdir "$out"
cd "$out"
mkdir overlay test
for name in installed.patch input.sha256 output.sha256;do
 git -C "$source_repo" show "$rev:fixes/policy/$name" >"$name"
done
git -C "$source_repo" show "$rev:tests/nat44_protocol.py" >test/natcheck.py
lib=usr/lib/x86_64-linux-gnu/vpp_plugins
cat >stock.sha256 <<EOF
6db61ac7b4f78b584afad476ebb10893aeccc4ebbbe86db9bf20d85211b88d13  $lib/acl_plugin.so
bef9462c20d6f23babd18e4b556cc0dec67e649779a89414e8fcc42ed1208b28  $lib/nat_plugin.so
EOF
(cd "$root";sha256sum -c --quiet --strict "$out/input.sha256" "$out/stock.sha256")
while read -r hash path;do
 install -D -m "$(stat -c '%a' "$root/$path")" "$root/$path" "overlay/$path"
done <input.sha256
(cd overlay;git apply --whitespace=error "$out/installed.patch";sha256sum -c --strict --quiet "$out/output.sha256")
(cd "$obj";sha256sum --strict -c plugins.sha256)
for plugin in acl nat;do
 install -D -m 0644 "$obj/${plugin}_plugin.so" "overlay/$lib/${plugin}_plugin.so"
done
cp overlay/"$lib"/*.so test/
cp overlay/usr/libexec/vyos/conf_mode/vpp_{acl,nat_nat44}.py test/
cp overlay/usr/lib/python3/dist-packages/vyos/vpp/{acl/acl,nat/nat44}.py test/
(cd overlay;find . -type f -print0 |sort -z |xargs -0 sha256sum) >overlay.sha256
sha256sum test/*
