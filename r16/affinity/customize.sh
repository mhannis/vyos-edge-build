# Hub integration, common build inputs already verified.
cp "$here/07-peers.patch" src/
unit=src/3400/99-native-lab.conf
sed -i '/^ExecStartPre=.*grep -qF mss_clamp/a ExecStartPre=/bin/sh -ec \x27f=/config/native-lab/steering.conf; if test -f "$$f"; then test ! -L "$$f"; test "$$(stat -c %%u:%%a "$$f")" = 0:600; cat "$$f" >>/run/qatlab/trial.conf; fi\x27' "$unit"
sed -i '/^ExecStartPost=.*rx-placement eth6 queue 1/c ExecStartPost=/bin/sh -ec \x27if test -f /config/native-lab/steering.conf; then exec /usr/bin/vppctl set interface rx-placement eth6 queue 1 worker 1; else exec /usr/bin/vppctl set interface rx-placement eth6 queue 1 worker 2; fi\x27' "$unit"
sed -i '/^linux-xfrm-tuning/a linux-xfrm-peers { peer 192.0.2.1 rx 0 tx 2 peer 192.0.2.2 rx 1 tx 1 }' smoke.sh
