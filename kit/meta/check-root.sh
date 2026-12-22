#!/bin/sh
# Read-only. Pass the root of the mounted, verified image, not the ISO directory.
set -eu
test "$#" = 1 || { echo "usage: check-root.sh MOUNTED-ROOT" >&2; exit 2; }
kit=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH='' cd -- "$1" && pwd)
test -f "$root/var/lib/dpkg/status"
test "$(wc -l < "$kit/versions")" = 10
test "$(wc -l < "$kit/stock.sha256")" = 19
while read -r name required
do
  value=$(dpkg-query --admindir="$root/var/lib/dpkg" -W -f='${db:Status-Abbrev} ${Version}' "$name")
  test "$value" = "ii  $required" || { echo "Unsupported package $name" >&2; exit 1; }
done < "$kit/versions"
cd "$root"
sha256sum --strict --quiet -c "$kit/stock.sha256"
test -d usr/lib/modules/6.18.68-1-vyos
test ! -e etc/systemd/system/vpp.service.d/90-qatlab.conf
echo 'Base matches 10 package versions and 19 file hashes'
