#!/bin/bash
set -euo pipefail
# Run under unshare -mnpf --mount-proc with the extracted root. No host NICs or PCI.
r=$(realpath "$1")
test -d "$r/var/lib/native-vpp-r2"
mount --make-rprivate /
mount -t proc proc "$r/proc"
mount -t tmpfs tmpfs "$r/sys"
mkdir -p "$r/sys/devices/system"
mount --bind /sys/devices/system "$r/sys/devices/system"
mount -o remount,ro,bind "$r/sys/devices/system"
mount -t tmpfs tmpfs "$r/run"
mount -t tmpfs tmpfs "$r/dev/shm"
mount --bind "$r/var/lib/native-vpp-r2/linux_nl_plugin.so" "$r/usr/lib/x86_64-linux-gnu/vpp_plugins/linux_nl_plugin.so"
mkdir "$r/run/vpp"
cat >"$r/run/startup" <<'EOF'
unix {
  nodaemon
  cli-listen /run/vpp/cli.sock
}
cpu { main-core 0 corelist-workers 1-4 }
plugins {
  plugin default { disable }
  plugin acl_plugin.so { enable }
  plugin linux_cp_plugin.so { enable }
  plugin mss_clamp_plugin.so { enable }
  plugin linux_nl_plugin.so { enable }
}
linux-xfrm-nl {
  enable-route-mode-ipsec
  interface ipsec
}
linux-xfrm-tuning { outbound-worker 0 tcp-mss4 1398 }
EOF
ulimit -c 0
chroot "$r" /usr/bin/vpp -c /run/startup >"$r/run/smoke.log" 2>&1 &
vp=$!
trap 'kill "$vp" 2>/dev/null || true' EXIT
for i in {1..25};do
 if test -S "$r/run/vpp/cli.sock";then
   chroot "$r" /usr/bin/vppctl show plugins|grep '25.10.0-81-edge-r8'
   chroot "$r" /usr/bin/vppctl show edge ipsec punts |grep -q "unknown-tunnel4 0"
   chroot "$r" /usr/bin/vppctl show edge qat guard |grep -qx "guard-active 0[[:space:]]*"
   chroot "$r" /usr/bin/vppctl show threads|grep -c vpp_wk
   exit 0
 fi
 sleep 0.3
done
tail -10 "$r/run/smoke.log"
exit 1
