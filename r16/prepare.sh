#!/usr/bin/env bash
# Operate only in the freshly copied kit after validating its original hashes.
set -euo pipefail
role=$1
here=$(cd "$(dirname "$0")" && pwd)
case "$role" in 680|3400) ;; *) exit 2;; esac
version=r16-public
pkg=16.0~public1-1
if [[ -n ${EDGE_R16_OVERLAY:-} ]]; then
  version=r16
  pkg=16.0-1
  cp "$EDGE_R16_OVERLAY/08.patch" src/
fi
sed -i -e "s/-r9/-$version/g" -e "s/9\.0-1/$pkg/g" author.sh compile.sh deb.sh smoke.sh test-live.py
sed -i "s/edge680-$version/edge$role-$version/g" test-live.py
if [[ $role == 3400 ]]; then
  here=$here/affinity
  source "$here/customize.sh"
  here=${here%/affinity}
else
  branch=$here/branch-workers
  source "$branch/customize.sh"
fi
for manifest in "$here/r14" "$here/r15"; do source "$manifest/customize.sh"; done
cp "$here/13-rekey.patch" "$here/14-policy-$role.patch" src/
if [[ $version == r16-public ]]; then
  # Keep tuning explicit. Never rewrite an operator's active configuration.
  cp "$here/$role.cli" "src/$role/tuning.cli"
  sed -i '/^  install -m 0644 versions stock.sha256/a\  install -m 0644 "$src/tuning.cli" "$meta/"' deb.sh
  sed -i 's/Private Edge lab/Edge community build/g' author.sh
fi
# Use a checked-in list for the transformed sources, independent of the build.
grep '  ./deps/' inputs.sha256 >deps.sha256
cat deps.sha256 "$here/locks/$role.sources" >inputs.sha256
if [[ $version == r16 ]]; then
  cat deps.sha256 "$EDGE_R16_OVERLAY/$role.sources" >inputs.sha256
fi
sha256sum --strict --quiet -c inputs.sha256
# New, unlisted source files could otherwise be picked up by glob expansion.
diff -u <(awk '{print $2}' inputs.sha256 | LC_ALL=C sort) \
        <(find . -type f ! -path ./inputs.sha256 ! -path ./deps.sha256 | LC_ALL=C sort)
