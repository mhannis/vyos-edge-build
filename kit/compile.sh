#!/bin/bash
# Run from an empty Linux work directory with kit, target and role exported.
set -euo pipefail
umask 022
export LC_ALL=C TZ=UTC SOURCE_DATE_EPOCH=1797948000
w=$PWD
mkdir fd queue dev build build/linux-cp feed
tar xzf "$kit/deps/vpp.tgz" -C fd --strip-components=1
tar xzf "$kit/deps/upstream.tgz" -C queue --strip-components=1
for dep in "$kit"/deps/*.deb; do dpkg-deb -x "$dep" dev;done
test "$(dpkg-deb -f "$kit/deps/vpp-dev.deb" Version)" = "$(awk '$1=="vpp"{print $2}' "$kit/meta/versions")"
(
 cd fd
 for change in ../queue/patches/vpp/*.patch "$kit"/src/0*.patch;do
  git apply --whitespace=nowarn "$change"
 done
)
d=$w/dev/usr
s=$w/fd/src
p=$s/plugins/linux-cp
export PYTHONPATH="$d/lib/python3/dist-packages"
cd build
sed -n '/^lcp_xfrm_bind_inputs (u32 sw_if_index, ipsec_sa_t \*out, u32 reqid,$/,/^}/p' "$p/lcp_ipsec.c" >bind-function
test -s bind-function
{ echo 'static int'; cat bind-function; } > bind-inputs.inc
gcc -Wall -Werror -I. "$kit/test-inputs.c" -o test-inputs
./test-inputs
for kind in C JSON;do
  ext=h; if test "$kind" = JSON;then ext=json;fi
  python3 "$s/tools/vppapigen/vppapigen" --includedir "$s" --outputdir linux-cp --input "$p/lcp_nl.api" --output "linux-cp/lcp_nl.api.$ext" "$kind"
done
sed -i 's/25.10.0-lab-xfrm-r2/25.10.0-81-edge-r9/' "$p/lcp_nl.c"
grep -q '25.10.0-81-edge-r9' "$p/lcp_nl.c"
cp "$kit/src/punt_cli.c" "$p/lcp_punt_cli.c"
gcc -Wall -Werror "$kit/test-qat.c" -o test-qat
./test-qat
cp "$kit/src/qat_guard.c" "$p/lcp_qat_guard.c"
cp "$kit/src/qat_bounds.h" "$p/"
for name in lcp_qat_guard lcp_nl_api lcp_router lcp_nl lcp_ipsec lcp_xfrm_nl lcp_qat lcp_punt_cli;do
  gcc -c -o "$name.o" -O2 -fPIC -fno-strict-aliasing -fstack-protector-strong -D_FORTIFY_SOURCE=2 -march=x86-64-v2 -mtune=generic -D_GNU_SOURCE -Werror=implicit-function-declaration -ffile-prefix-map="$w"=/build -I. -I"$s/plugins" -I"$s" -I"$d/include" -I"$d/include/libnl3" "$p/$name.c"
done
lib="$target/usr/lib/x86_64-linux-gnu"
gcc -shared -o linux_nl_plugin.so -Wl,-z,relro,-z,now,-z,noexecstack lcp_*.o "$lib"/libnl-xfrm-3.so.200 "$lib"/liblcp.so.25.10.0 "$lib"/libnl-3.so.200 "$lib"/libnl-route-3.so.200
strip --strip-debug linux_nl_plugin.so
cd "$w"
tar xf "$kit/deps/go.tar.gz"
cp "$kit"/src/{go.mod,go.sum,*.go} feed/
tar xf "$kit/deps/vendor.tgz" -C feed
export PATH="$w/go/bin:$PATH" GOCACHE="$w/cache" GOTOOLCHAIN=local GOPROXY=off CGO_ENABLED=0 GOFLAGS="-mod=vendor -buildvcs=false" GOTELEMETRY=off
cd feed
go test ./...
go build -trimpath -ldflags='-s -w' -o ../build/lab-feed .
cd ../build
sha256sum linux_nl_plugin.so lab-feed

