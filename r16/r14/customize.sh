# Sourced from the checked staging kit after model-specific edits.
if [[ $role == 680 ]]; then cp "$manifest/placement.awk" src/680/; fi
cp "$manifest"/../startup/{10-xfrm-interface,11-lcp-namespace}.patch src/
cp "$manifest/liblcp.sh" .
if [[ $role == 3400 ]]; then cp "$manifest/12-hub-owner.patch" src/; fi
sed -i -e 's|"/src/0\*\.patch|"/src/[01]*.patch|' \
       -e '/^lib=.*x86_64-linux-gnu/a source "$kit/liblcp.sh"' \
       -e 's|"$lib"/liblcp.so.25.10.0|./liblcp.so.25.10.0|' compile.sh
sed -i 's/0644 linux_nl_plugin.so/0644 liblcp.so.25.10.0 linux_nl_plugin.so/' deb.sh
sed -i 's/build\/linux_nl_plugin.so build\/lab-feed/build\/linux_nl_plugin.so build\/liblcp.so.25.10.0 build\/lab-feed/' author.sh
sed -i '/^BindReadOnlyPaths=.*linux_nl_plugin/a BindReadOnlyPaths=/var/lib/native-vpp-r2/liblcp.so.25.10.0:/usr/lib/x86_64-linux-gnu/liblcp.so.25.10.0' "src/$role/99-native-lab.conf"
sed -i '/^mount --bind .*linux_nl_plugin/a mount --bind "$r/var/lib/native-vpp-r2/liblcp.so.25.10.0" "$r/usr/lib/x86_64-linux-gnu/liblcp.so.25.10.0"' smoke.sh
sed -i '/^   exit 0/i\   if grep -q clib_c11_violation "$r/run/smoke.log"; then exit 1; fi' smoke.sh
grep -qF 'src/[01]*.patch' compile.sh
grep -qF 'build/liblcp.so.25.10.0' author.sh
