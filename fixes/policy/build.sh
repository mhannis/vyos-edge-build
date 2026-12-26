#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Only build candidate plugins in a new scratch directory. No installation.
set -euo pipefail
export LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH=1797948000
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
inputs=$(realpath -e "${1:?locked dependency directory}")
image=$(realpath -e "${2:?unpacked R16 candidate root}")
out=$(realpath -m "${3:?new scratch directory}")
mkdir "$out"
cd "$out"
mkdir fd queue dev deps root
for name in vpp.tgz upstream.tgz python3-ply.deb;do
  cp "$inputs/$name" deps/
done
for name in vpp-dev.deb libvppinfra-dev.deb;do
  cp "$repo/r16/headers/$name" deps/
done
for f in deps/*;do
  grep -F "  ./$f" "$repo/kit/inputs.sha256" | sha256sum --quiet --strict -c -
done
for f in deps/*.deb;do dpkg-deb -x "$f" dev;done
mkdir -p root/usr/lib/x86_64-linux-gnu
cp "$image/usr/lib/x86_64-linux-gnu/libnat.so.25.10.0" root/usr/lib/x86_64-linux-gnu/
echo "9e4e746ed63ee6ba12697fba3183ed0cc71e7302886eccf7905add43bf27269f  root/usr/lib/x86_64-linux-gnu/libnat.so.25.10.0" | sha256sum -c -
tar xzf deps/vpp.tgz --strip-components=1 -C fd
tar xzf deps/upstream.tgz --strip-components=1 -C queue
(
 cd fd
 for patch in ../queue/patches/vpp/*.patch;do git apply --whitespace=nowarn "$patch";done
 git apply --whitespace=error "$here/wan-rebind.patch" "$here/acl-policy.patch"
 cp "$here/pre_nat_guard.c" src/plugins/nat/nat44-ed/
)
base=$PWD
s=$PWD/fd/src
d=$PWD/dev/usr
export PYTHONPATH=$d/lib/python3/dist-packages
mkdir -p obj/{nat/nat44-ed,nat/lib,acl}
ln -sfn . obj/plugins
cd obj
for api in acl/acl_types nat/lib/nat_types acl/acl nat/nat44-ed/nat44_ed;do
  if [ ! -e "$api.api_json.h" ];then
    python3 "$s/tools/vppapigen/vppapigen" --includedir "$s" --outputdir "$(dirname "$api")" --input "$s/plugins/$api.api" --output "$api.api.h" C
    python3 "$s/tools/vppapigen/vppapigen" --includedir "$s" --outputdir "$(dirname "$api")" --input "$s/plugins/$api.api" --output "$api.api.json" JSON
    cmp "$api.api_enum.h" "$d/include/vpp_plugins/$api.api_enum.h"
  fi
done
export s d base
compile() {
 src="$s/plugins/$1"; obj="$(basename "$1" .c).o"
 if [ ! -e "$obj" ] || [ "$src" -nt "$obj" ] || [ "$s/plugins/nat/nat44-ed/nat44_ed.h" -nt "$obj" ] || [ "$s/plugins/acl/types.h" -nt "$obj" ];then
 gcc -c -o "$obj" -O2 -fPIC -fno-strict-aliasing -fstack-protector-strong -D_FORTIFY_SOURCE=2 -march=x86-64-v2 -mtune=generic -D_GNU_SOURCE -Wno-address-of-packed-member -Werror=implicit-function-declaration -ffile-prefix-map="$base"=/build -I. -I"$d/include" -I"$s/plugins" -I"$s" -I"$d/include/vpp_plugins" "$src" || exit 1
 fi
}
export -f compile
for kind in nat acl;do
 if [ "$kind" = nat ];then
 files=$(cd "$s/plugins";echo nat/nat44-ed/*.c)
 libs="$base/root/usr/lib/x86_64-linux-gnu/libnat.so.25.10.0"
 else
 files=$(cd "$s/plugins";echo acl/{acl,hash_lookup,lookup_context,sess_mgmt_node,dataplane_node,dataplane_node_nonip}.c)
 libs=""
 fi
 echo "$files" |xargs -P4 -n1 bash -c 'compile "$1"' _
 objs=$(for f in $files;do echo "$(basename "$f" .c).o";done)
 gcc -shared -o "$kind"_plugin.so -Wl,-z,relro,-z,now,-z,noexecstack $objs $libs
 strip --strip-debug "$kind"_plugin.so
done
sha256sum acl_plugin.so nat_plugin.so >plugins.sha256
cat plugins.sha256
