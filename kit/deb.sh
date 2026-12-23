#!/bin/bash
set -euo pipefail
umask 022
here=$PWD
export SOURCE_DATE_EPOCH=1797948000
cp "$kit"/meta/{versions,check-root.sh,stock.sha256} "$kit/src/qatlab-ipfeed.service" .
mkdir -p packages
deps=$(awk '{printf "%s%s (= %s)", (NR>1?", ":""),$1,$2}' versions)
for role in "$role"
do
  d=$(mktemp -d -p "$here")
  chmod 0755 "$d"
  unit=$d/etc/systemd/system
  bin=$d/var/lib/native-vpp-r2
  meta=$d/usr/share/native-vpp-lab
  src=$kit/src/$role
  mkdir -p "$unit"/{timers.target.wants,vpp.service.d,qatlab-ipfeed.timer.d} "$d/DEBIAN" "$bin" "$meta" "$d/etc/qatlab"
  chmod 0700 "$bin" "$d/etc/qatlab"
  cat >"$d/DEBIAN/control" <<EOF
Package: vyos-lab-edge-$role
Version: 9.0-1
Section: net
Priority: optional
Architecture: amd64
Maintainer: Private Lab <lab@localhost.invalid>
Depends: $deps
Conflicts: vyos-lab-edge-$(if test "$role" = 680;then echo 3400;else echo 680;fi)
Description: Isolated Edge $role lab dataplane for a qualified VyOS image
 Includes a private VPP plugin and a static LAN ACL refresher.
EOF
  install -m 0644 versions stock.sha256 "$meta/"
  install -m 0755 check-root.sh "$meta/"
  if [[ "$role" == 3400 ]]; then
    install -m 0644 "$src/wan.cli" "$meta/"
  fi
  install -m 0755 lab-feed "$bin/"
  install -m 0644 linux_nl_plugin.so "$kit/dpdk_plugin.so" "$bin/"
  install -m 0600 "$src"/{devices.conf,mss.conf,profile} "$bin/"
  install -m 0644 "$src/99-native-lab.conf" "$unit/vpp.service.d/"
  install -m 0644 "$src/99-feed-boot.conf" "$unit/qatlab-ipfeed.timer.d/"
  install -m 0644 "$kit/src/qatlab-ipfeed.timer" qatlab-ipfeed.service "$unit/"
  ln -s ../qatlab-ipfeed.timer "$unit/timers.target.wants/qatlab-ipfeed.timer"
  ln -s /config/native-lab/identity "$d/etc/qatlab/identity"
  ln -s /config/native-lab/role "$d/etc/qatlab/role"
  cat >"$d/DEBIAN/postinst" <<'END'
#!/bin/sh
set -eu
# This package is for a clean build chroot with a populated dpkg database.
if test "$1" = configure;then
  /usr/share/native-vpp-lab/check-root.sh /
fi
END
  chmod 0755 "$d/DEBIAN/postinst"
  (cd "$d";find etc var usr -type f ! -name payload.sha256.tmp0 -print0 | LC_ALL=C sort -z | xargs -0 sha256sum) >"$meta/payload.sha256.tmp0"
  # Exclude the manifest itself.
  sed -i '/  usr\/share\/native-vpp-lab\/payload.sha256.tmp0$/d' "$meta/payload.sha256.tmp0"
  mv "$meta/payload.sha256.tmp0" "$meta/payload.sha256"
  dpkg-deb -Zxz --root-owner-group --build "$d" "$here/packages/vyos-lab-edge-${role}_9.0-1_amd64.deb"
  testdir=$(mktemp -d -p "$here")
  dpkg-deb -x "$here/packages/vyos-lab-edge-${role}_9.0-1_amd64.deb" "$testdir"
  (cd "$testdir";sha256sum --strict --quiet -c usr/share/native-vpp-lab/payload.sha256; test -f etc/systemd/system/timers.target.wants/qatlab-ipfeed.timer)
  test "$(readlink "$testdir/etc/qatlab/identity")" = /config/native-lab/identity
  test "$(readlink "$testdir/etc/qatlab/role")" = /config/native-lab/role
done
(cd packages;sha256sum *.deb >SHA256SUMS)

