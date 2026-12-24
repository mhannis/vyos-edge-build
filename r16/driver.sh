#!/usr/bin/env bash
set -euo pipefail
role=$1
r=$(cd "$(dirname "$0")" && pwd)
cd "$2"
sha256sum --strict -c "$r/../driver/plugin.sha256"
if [[ -n ${EDGE_R16_OVERLAY:-} ]]; then
  (cd vpp/fd; git apply "$EDGE_R16_OVERLAY/adapter.patch")
  cp vpp/fd/src/plugins/dpdk/cryptodev/cryptodev_raw_data_path.c vp/cryptodev/
  bash "$r/../driver/plugin.sh"
  sha256sum --strict -c "$EDGE_R16_OVERLAY/680.plugin"
fi
if [[ $role == 3400 ]]; then
  mkdir vp/device
  cp "$r/affinity/steer.h" vp/device/
  sed -e '/^#include <vppinfra\/error.h>/a #include "steer.h"' \
      -e '/^  rte_eth_allmulticast_enable (xd->port_id);/a\  edge_rx_start (xd);' \
      -e '/^  rte_eth_allmulticast_disable (xd->port_id);/i\  edge_rx_stop (xd);' \
      vpp/fd/src/plugins/dpdk/device/common.c >vp/device/common.c
  cp vpp/fd/src/plugins/dpdk/device/device.c vp/device/
  patch --batch --fuzz=0 -p1 -d vp/device <"$r/r15/lifecycle.patch"
  bash "$r/r15/test-lifecycle.sh" "$PWD"
  bash "$r/../driver/plugin.sh"
fi
if [[ -n ${EDGE_R16_OVERLAY:-} ]]; then
  sha256sum --strict -c "$EDGE_R16_OVERLAY/$role.plugin"
else
  sha256sum --strict -c "$r/locks/$role.plugin"
fi
