#!/bin/bash
set -euo pipefail
export TZ=UTC LC_ALL=C
unset SOURCE_DATE_EPOCH
umask 022
w=$PWD
export name=2026.12.22-0014-rolling-edge${role}-r6
test "$target" = "$w/root"
install -m 0644 build/packages/*.deb root/tmp/edge.deb
chroot root /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root LC_ALL=C DEBIAN_FRONTEND=noninteractive /usr/bin/dpkg --log=/dev/null --no-triggers -i /tmp/edge.deb
unlink root/tmp/edge.deb
# Patch the pinned VyOS CLI entry points in the image, never the build host.
(
 cd root
 for fix in acl installer; do
   sha256sum --strict -c "$kit/meta/$fix.sha256"
   git apply --whitespace=nowarn "$kit/src/$fix.patch"
 done
 sha256sum usr/libexec/vyos/{conf_mode/vpp_acl,op_mode/image_installer}.py >usr/share/native-vpp-lab/integration.sha256
 test -x usr/bin/rsync
)
python3 "$kit/test-hooks.py" root
(cd root;sha256sum --strict --quiet -c usr/share/native-vpp-lab/payload.sha256)
bash "$kit/meta/check-root.sh" root
test "$(dpkg-query --admindir="$target/var/lib/dpkg" -W -f='${Status}' vyos-lab-edge-"$role")" = 'install ok installed'
python3 - <<'PY'
import os,json,uuid
from pathlib import Path
name=os.environ['name']
p=Path("tree/version.json")
v=json.loads(p.read_bytes())
old=v['version']
assert old=='2026.12.22-0014-rolling'
v.update(version=name,built_by="Private Edge lab",build_comment="Custom lab remix of "+old+" with native VPP and ACL package",build_uuid=str(uuid.uuid5(uuid.NAMESPACE_DNS,name+".invalid")),built_on="Tue 22 Dec 2026 14:00 UTC")
for dest in (p,Path("root/usr/share/vyos/version.json")):
 dest.write_text(json.dumps(v,sort_keys=True)+"\n")
for n in ("root/opt/vyatta/etc/version","root/etc/os-release","tree/.disk/info","tree/isolinux/menu.cfg"):
 p=Path(n)
 text=p.read_text()
 assert old in text
 p.write_text(text.replace(old,name))
p=Path("tree/live/filesystem.packages")
p.write_text("\n".join(sorted(p.read_text().splitlines()+["vyos-lab-edge-"+os.environ["role"]+"\t6.0-1"]))+"\n")
PY
mksquashfs root rootfs.new -noappend -comp xz -Xbcj x86 -b 256K -always-use-fragments -reproducible -processors 10 -no-progress -mkfs-time 1797948000 -all-time 1797948000 >squash.log
mv -f rootfs.new tree/live/filesystem.squashfs
chmod 0444 tree/live/filesystem.squashfs
(cd tree;cut -c67- sha256sum.txt |while IFS= read -r f; do sha256sum "$f"; done >../newsha;cat ../newsha >sha256sum.txt;sha256sum --quiet --strict -c sha256sum.txt)
guid=$(python3 -c 'import uuid,sys; print(uuid.uuid5(uuid.NAMESPACE_URL,sys.argv[1]).hex)' "$name")
iso=$w/vyos-$name-amd64.iso
xorriso -as mkisofs -r -J -joliet-long -iso-level 3 -V VyOS --gpt_disk_guid "$guid" --modification-date=2026122214000000 --set_all_file_dates 2026122214000000 \
 -isohybrid-mbr "--interval:local_fs:0s-15s:zero_mbrpt,zero_gpt,zero_apm:$base" -partition_cyl_align on -partition_offset 16 -partition_hd_cyl 64 -partition_sec_hd 32 --mbr-force-bootable -apm-block-size 2048 -iso_mbr_part_type 0x00 \
 -c isolinux/boot.cat -b isolinux/isolinux.bin -no-emul-boot -boot-load-size 4 -boot-info-table -eltorito-alt-boot -e boot/grub/efi.img -no-emul-boot -boot-load-size 9600 -isohybrid-gpt-basdat -isohybrid-apm-hfsplus -o "$iso" tree >author.log 2>&1 || { tail -20 author.log; exit 1; }
xorriso -indev "$iso" -report_el_torito plain -report_system_area plain >layout.log 2>&1
grep -q 'BIOS' layout.log
grep -q 'UEFI' layout.log
xorriso -osirrox on -indev "$iso" -extract / verified >check.log 2>&1
(cd verified; sha256sum --quiet --strict -c sha256sum.txt)
cmp tree/live/filesystem.squashfs verified/live/filesystem.squashfs
sha256sum build/packages/*.deb build/linux_nl_plugin.so build/lab-feed verified/live/filesystem.squashfs vyos-*.iso >results.sha256
cat results.sha256

