# Sourced inside the verified 680 kit, before re-locking changed inputs.
cp "$branch/09-workers.patch" src/
unit=src/680/99-native-lab.conf
sed -i 's/linux-xfrm-tuning { outbound-worker/linux-xfrm-tuning { inbound-worker 2 outbound-worker/' "$unit" smoke.sh
sed -i '/^  install .*99-native-lab.conf/a\  install -m 0644 "$src/placement.awk" "$meta/"' deb.sh
sed -i '/^ExecStartPost=.*rx-placement eth5 queue 3/r /dev/stdin' "$unit" <<'POST'
ExecStartPost=/usr/bin/vppctl set interface rx-placement eth4 queue 0 worker 2
ExecStartPost=/usr/bin/vppctl set interface rx-placement eth4 queue 1 worker 2
ExecStartPost=/usr/bin/vppctl set interface rx-placement eth4 queue 2 worker 2
ExecStartPost=/usr/bin/vppctl set interface rx-placement eth4 queue 3 worker 2
ExecStartPost=/bin/sh -ec '/usr/bin/vppctl show interface rx-placement | /usr/bin/awk -f /usr/share/native-vpp-lab/placement.awk'
POST
grep -q 'placement.awk' deb.sh
grep -q 'placement.awk' "$unit"
