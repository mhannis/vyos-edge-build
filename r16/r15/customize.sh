# Sourced after the R14 integration edits to the verified kit.
mkdir -p src/ready
cp "$manifest"/ready/*.go src/ready/
unit=src/$role/99-native-lab.conf
sed -i -e '/^ExecStartPre=\/usr\/bin\/sleep 0.5$/d' \
  -e "s|^ExecStartPre=-/usr/sbin/adf_ctl qat_dev0 up$|ExecStartPre=/var/lib/native-vpp-r2/qat-ready $role|" "$unit"
grep -qxF "ExecStartPre=/var/lib/native-vpp-r2/qat-ready $role" "$unit"
if grep -Eq 'sleep 0\.5|adf_ctl' "$unit"; then exit 1; fi
sed -i '/^cd feed$/a cp -r "$kit/src/ready" .\ngo build -trimpath -ldflags="-s -w" -o ../build/qat-ready ./ready' compile.sh
sed -i 's/install -m 0755 lab-feed /install -m 0755 lab-feed qat-ready /' deb.sh
sed -i 's|build/lab-feed verified/|build/lab-feed build/qat-ready verified/|' author.sh
