#!/usr/bin/env bash
# Recreate the locked R4 build inputs using only public upstream services.
set -euo pipefail
umask 022
export LC_ALL=C TZ=UTC
repo=$(cd "$(dirname "$0")/.." && pwd)
dest=$(realpath -m "${1:?pass a new or partially populated input directory}")
mkdir -p "$dest"
cd "$dest"
mkdir -p cc-debs deps
ubuntu=https://archive.ubuntu.com/ubuntu/pool/main
base=2026.12.22-0014-rolling
iso=vyos-$base-generic-amd64.iso
taropts=(--sort=name --owner=0 --group=0 --numeric-owner --mtime=@1797948000)
fetch() {
  local file=$1 source=$2 manifest=$3 name=$4 digest
  digest=$(awk -v entry="$name" '$2==entry {print $1}' "$manifest")
  [[ $digest =~ ^[a-f0-9]{64}$ ]] || { echo "No unique lock for $name" >&2;exit 1; }
  if [[ -f $file ]] && echo "$digest  $file" |sha256sum -c --quiet -; then return; fi
  [[ ! -e $file ]] || { echo "Refusing to replace $file" >&2;exit 1; }
  echo "Obtaining $file"
  curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --connect-timeout 20 -o "$file.part" "$source"
  echo "$digest  $file.part" |sha256sum -c -
  mv "$file.part" "$file"
}
dep() { fetch "deps/$1" "$2" "$repo/kit/inputs.sha256" "./deps/$1"; }
while read -r hash name; do
  case "$name" in
    libc6*) dir=g/glibc;;
    linux-libc-dev*) dir=l/linux;;
    libgcc-s1*) dir=g/gcc-14;;
    *13-*) dir=g/gcc-13;;
    *) dir=b/binutils;;
  esac
  fetch "cc-debs/$name" "$ubuntu/$dir/$name" "$repo/locks/compiler.sha256" "$name"
done <"$repo/locks/compiler.sha256"
tar "${taropts[@]}" -cf toolchain-r4.tar cc-debs
dep libmnl-dev.deb "$ubuntu/libm/libmnl/libmnl-dev_1.0.5-2build1_amd64.deb"
for n in libnl-3-dev libnl-route-3-dev libnl-xfrm-3-dev; do
 dep "$n.deb" "$ubuntu/libn/libnl3/${n}_3.7.0-0.3build1.1_amd64.deb"
done
dep python3-ply.deb "$ubuntu/p/ply/python3-ply_3.11-6_all.deb"
# The original public binary pool rotated this revision out. Never follow latest.
for n in libvppinfra-dev vpp-dev; do
  file="deps/$n.deb"
  if [[ ! -e $file ]]; then cp "$repo/r16/headers/$n.deb" "$file"; fi
  grep -F "  ./$file" "$repo/kit/inputs.sha256" | sha256sum --strict -c -
done
dep upstream.tgz https://codeload.github.com/vyos/vyos-vpp-patches/tar.gz/a55bba33f
# The branch archive has to match a7cd1df3480f9776a09df773550b4c499f49d3d8 byte for byte.
dep vpp.tgz https://codeload.github.com/FDio/vpp/tar.gz/refs/heads/stable/2510
dep go.tar.gz https://go.dev/dl/go1.27.5.linux-amd64.tar.gz
if [[ ! -f deps/vendor.tgz ]];then
  stage=$(mktemp -d)
  tar xf deps/go.tar.gz -C "$stage"
  mkdir "$stage/module"
  cp "$repo"/kit/src/{go.mod,go.sum,*.go} "$stage/module/"
  (
   cd "$stage/module"
   export PATH="$stage/go/bin:$PATH" GOTOOLCHAIN=local GOTELEMETRY=off GOWORK=off GOPROXY=https://proxy.golang.org GOSUMDB=sum.golang.org GOFLAGS=''
   go mod vendor
   cmp go.sum "$repo/kit/src/go.sum"
   tar "${taropts[@]}" -czf "$dest/deps/vendor.tgz" vendor
  )
  echo "Isolated Go workspace left in $stage"
fi
grep '  ./deps/' "$repo/kit/inputs.sha256" | sha256sum --strict -c -
tar "${taropts[@]}" -cf deps-r4.tar deps
for n in "$iso.minisig" "$iso";do
  fetch "$n" "https://github.com/vyos/vyos-nightly-build/releases/download/$base/$n" "$repo/locks/inputs.sha256" "$n"
done
sha256sum --strict -c "$repo/locks/inputs.sha256"
minisign -Vm "$iso" -P RWSIhkR/dkM2DSaBRniv/bbbAf8hmDqdbOEmgXkf1RxRoxzodgKcDyGq
