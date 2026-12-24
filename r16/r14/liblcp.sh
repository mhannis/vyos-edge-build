# Sourced by compile.sh in build/. Keep library objects out of lcp_*.o.
(
  mkdir lcp-lib
  so=liblcp.so.25.10.0
  for name in lcp_interface lcp_interface_sync lcp_mpls_sync lcp_adj lcp; do
    gcc -c -o "lcp-lib/$name.o" -O2 -fPIC -fno-strict-aliasing -fstack-protector-strong \
      -D_FORTIFY_SOURCE=2 -march=x86-64-v2 -mtune=generic -D_GNU_SOURCE \
      -Werror=implicit-function-declaration -ffile-prefix-map="$w"=/build \
      -I. -I"$s/plugins" -I"$s" -I"$d/include" -I"$d/include/libnl3" "$p/$name.c"
  done
  gcc -shared -o "$so" -Wl,-soname,"$so" -Wl,-z,relro,-z,now,-z,noexecstack \
    lcp-lib/*.o "$lib/libnl-3.so.200" "$lib/libnl-route-3.so.200"
  strip --strip-debug "$so"
  exports(){ nm -D --defined-only "$1" | awk '{print $2,$3}' | sort; }
  deps(){ readelf -d "$1" | awk '/NEEDED|SONAME/{print $NF}' | sort; }
  diff -u <(exports "$lib/$so") <(exports "$so")
  diff -u <(deps "$lib/$so") <(deps "$so")
  echo "783bf1c011b47bd027962ab8acfbc64d494be665de3ebf2b3a0fe3f6bd84557f  $so" | sha256sum -c -
)
