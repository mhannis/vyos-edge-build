#!/bin/bash
# Offline input cache optional. No changes to the build host's system libraries.
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
kit=$(realpath "$1")
mkdir -m 0700 "$2"
cd "$2"
mkdir pkg sys dpdk rdma vpp vpp/dev vpp/fd vp vp/cryptodev
if [[ -n ${EDGE_DRIVER_CACHE:-} ]]; then
 while read -r hash file; do cp "$EDGE_DRIVER_CACHE/$file" "$file"; done <"$src/sources.sha256"
else
 while read -r url file; do curl --retry 3 --proto '=https' --proto-redir '=https' -fLsS "$url" -o "$file";done <"$src/sources.urls"
 python3 -m pip download --disable-pip-version-check --only-binary=:all: --no-deps --dest . cmake==3.31.6
fi
sha256sum -c --strict "$src/sources.sha256"
python3 -m pip --disable-pip-version-check install --no-index --no-deps --target="$PWD/hosttools" cmake-*.whl
for f in pkg/*.deb;do dpkg-deb -x "$f" sys;done
ln -sfn ../lib/x86_64-linux-gnu/ld-linux-x86-64.so.2 sys/lib64/ld-linux-x86-64.so.2
tar xf dpdk.tar.xz -C dpdk --strip-components=1
tar xf rdma.tgz -C rdma --strip-components=1
tar xf "$kit/deps/vpp.tgz" -C vpp/fd --strip-components=1
for f in "$kit"/deps/*.deb;do dpkg-deb -x "$f" vpp/dev;done
(cd dpdk; git apply "$src/qat-25.07.patch")
mkdir queue
tar xf "$kit/deps/upstream.tgz" -C queue --strip-components=1
(cd vpp/fd; for f in ../../queue/patches/vpp/*.patch; do git apply --whitespace=nowarn "$f"; done; git apply "$src/adapter.patch")
cp vpp/fd/src/plugins/dpdk/cryptodev/cryptodev_raw_data_path.c vp/cryptodev/
sed -i 's|RTE_EAL_PMD_PATH|"/usr/lib/edge-dpdk/disabled"|' dpdk/lib/eal/common/eal_common_options.c
cp "$src/env" .
. ./env
export PATH=$d/hosttools/cmake/data/bin:$PATH
jobs=${EDGE_JOBS:-8}
cmake -S rdma -B rb -G Ninja -DENABLE_STATIC=1 -DENABLE_RESOLVE_NEIGH=0 -DNO_PYVERBS=1 -DENABLE_VALGRIND=0 -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib/x86_64-linux-gnu -DCMAKE_INSTALL_RUNDIR:PATH=/run -DCMAKE_SYSROOT=$PWD/sys -DCMAKE_C_FLAGS="-fPIC -ffile-prefix-map=$d=/build/edge-qat" -DNO_MAN_PAGES=ON >rdma.log 2>&1
ninja -C rb -j"$jobs" >rn.log 2>&1
DESTDIR=$d/sys cmake --install rb >ri.log
python3 "$src/order-rdma.py" "$d/sys/usr/lib/x86_64-linux-gnu"
meson setup b2 dpdk --prefix=$d/inst --libdir lib -Ddefault_library=static -Dtests=false -Denable_driver_sdk=true -Dibverbs_link=static -Dplatform=generic -Ddisable_apps='*' -Denable_drivers='bus/auxiliary,bus/pci,bus/vdev,common/qat,common/mlx5,crypto/qat,net/intel/ixgbe,net/mlx5,mempool/ring,mempool/stack' --buildtype=release >meson.log 2>&1 || { tail -15 meson.log; exit 1; }
ninja -C b2 -j"$jobs" install >ninja.log 2>&1
python3 "$src/test-pmd.py" "$PWD"
python3 "$src/test-queue.py" "$PWD"
bash "$src/plugin.sh"
sha256sum -c --strict "$src/plugin.sha256"
