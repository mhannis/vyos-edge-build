set -eu
. ./env
w=$PWD/vpp
s=$w/fd/src
p=$s/plugins/dpdk
mkdir -p vobj
for f in buffer main device/{cli,common,device,driver,flow,format,init,node} cryptodev/{cryptodev,cryptodev_op_data_path,cryptodev_raw_data_path}; do
 src=$p/$f.c
 if [[ -f vp/$f.c ]]; then src=vp/$f.c; fi
 gcc $CFLAGS -O3 -fno-strict-aliasing -D_GNU_SOURCE -Werror=implicit-function-declaration -Wno-address-of-packed-member -I"$s/plugins" -I"$s" -I"$w/dev/usr/include" -I"$d/inst/include" -I"$d/dpdk/drivers/bus/vmbus" -I"$p/cryptodev" -I"$p/device" -I"$p" -include rte_config.h -c "$src" -o "vobj/${f##*/}.o" >"vobj/${f##*/}.log" 2>&1 &
 pids+=("$!")
done
for pid in "${pids[@]}";do wait "$pid" || { grep -h "error:" vobj/*.log |head; exit 1; }; done
if grep -h 'error:' vobj/*.log|sort -u |head -10|grep .; then exit 1; fi
gcc $LDFLAGS -shared -o dpdk_plugin.so -Wl,-z,relro,-z,now,-z,noexecstack -Wl,--exclude-libs,ALL vobj/*.o -Wl,--whole-archive inst/lib/librte_{bus_*,mempool_*,common_*,net_*}.a -Wl,--no-whole-archive -Wl,--start-group inst/lib/librte_*.a -Wl,--whole-archive sys/usr/lib/x86_64-linux-gnu/libmlx5.a -Wl,--no-whole-archive sys/usr/lib/x86_64-linux-gnu/libibverbs.a -Wl,--end-group -lnuma -lcrypto -lnl-route-3 -lnl-3 -lm -ldl -pthread
strip --strip-debug dpdk_plugin.so
readelf -d dpdk_plugin.so|grep NEEDED
if nm -D -u dpdk_plugin.so | grep -E "rte_|mlx|ibv_|verbs_provider|qat_|GLIBC_2\.3[7-9]";then exit 1;fi
