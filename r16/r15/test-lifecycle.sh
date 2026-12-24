#!/bin/bash
# Compile just the real control-path functions against an isolated fake PMD.
set -euo pipefail
dir=$(cd "$(dirname "$0")" && pwd)
device=$(realpath "${1:?R15 driver build root}/vp/device")
work=$(mktemp -d)
trap 'rm -f "$work/lifecycle.inc" "$work/test"; rmdir "$work"' EXIT
sed -n '/^edge_rx_stop (/,$p' "$device/steer.h" | sed '/^static clib_error_t /,$d' >"$work/lifecycle.inc"
grep -q 'edge_rx_mac_changed (xd);' "$device/device.c"
grep -q 'edge_rx_stopped (xd, stop_rc);' "$device/common.c"
cc -std=c11 -Wall -Werror -I"$work" "$dir/test-lifecycle.c" -o "$work/test"
"$work/test"
