#!/usr/bin/env bash
set -euo pipefail
role=$1
cd "$2"
case "$role" in
  680) module=qat_c3xxx; worker=0; ports=4; lan=eth5; other=3400;;
  3400) module=qat_c62x; worker=2; ports=3; lan=eth6; other=680;;
  *) exit 2;;
esac
flavor=${3:?release flavor}
version=2026.12.22-0014-rolling-edge$role-$flavor
grep -qF "$version" root/opt/vyatta/etc/version
grep -qF "$version" verified/version.json
grep -qF "vyos-lab-edge-$role" verified/live/filesystem.packages
if grep -qF "vyos-lab-edge-$other" verified/live/filesystem.packages;then exit 1; fi
d=root/var/lib/native-vpp-r2
u=root/etc/systemd/system
p=$u/vpp.service.d/99-native-lab.conf
test "$(readlink root/etc/qatlab/identity)" = /config/native-lab/identity
test "$(readlink root/etc/qatlab/role)" = /config/native-lab/role
test ! -e root/opt/vyatta/etc/config/native-lab
test -x "$d/lab-feed"
test -f "$u/timers.target.wants/qatlab-ipfeed.timer"
grep -qF "modprobe $module" "$p"
grep -qF "devices $ports }" "$p"
grep -qF "outbound-worker $worker tcp-mss4 1398" "$p"
test "$(grep -c "rx-placement $lan queue .* worker $worker" "$p")" = "$ports"
grep -qF 'edge qat guard enable' "$p"
grep -qF 'guard-active 1' "$p"
grep -qF 'set ipsec async mode on' "$p"
grep -qF 'show edge qat pmd' "$p"
cmp ../kit/dpdk_plugin.so "$d/dpdk_plugin.so"
cmp build/linux_nl_plugin.so "$d/linux_nl_plugin.so"
cmp build/lab-feed "$d/lab-feed"
echo "Edge $role package, profiles, feed timer and plugin match"
(cd root && sha256sum --strict -c usr/share/native-vpp-lab/integration.sha256)
grep -q "copy_upgrade_config(DIR_CONFIG" root/usr/libexec/vyos/op_mode/image_installer.py
grep -q "lab-feed', 'bind'" root/usr/libexec/vyos/conf_mode/vpp_acl.py

if [[ "$role" == 3400 ]]; then
  grep -qx 'set vpp settings interface eth5 num-rx-desc 8192' root/usr/share/native-vpp-lab/wan.cli
else
  test ! -e root/usr/share/native-vpp-lab/wan.cli
fi

cmp build/liblcp.so.25.10.0 "$d/liblcp.so.25.10.0"
cmp build/qat-ready "$d/qat-ready"
test -x "$d/qat-ready"
grep -qxF "ExecStartPre=/var/lib/native-vpp-r2/qat-ready $role" "$p"
grep -qxF 'BindReadOnlyPaths=/var/lib/native-vpp-r2/liblcp.so.25.10.0:/usr/lib/x86_64-linux-gnu/liblcp.so.25.10.0' "$p"
if [[ $role == 680 ]]; then
  grep -qF 'inbound-worker 2 outbound-worker 0' "$p"
  test "$(grep -c 'rx-placement eth4 queue .* worker 2' "$p")" = 4
  cmp ../kit/src/680/placement.awk root/usr/share/native-vpp-lab/placement.awk
else
  grep -qF 'rx-placement eth6 queue 1 worker 1' "$p"
fi
if [[ $flavor == r16-public ]]; then
  cmp ../kit/src/"$role"/tuning.cli root/usr/share/native-vpp-lab/tuning.cli
  test "$(wc -l <root/usr/share/native-vpp-lab/tuning.cli)" = 10
fi
test ! -e root/config/native-lab
test ! -e root/etc/qatlab/steering.conf
test -z "$(find root/etc/qatlab -type f -print -quit)"
echo "Verified R16 model, library, readiness, queue placement and configuration isolation"
