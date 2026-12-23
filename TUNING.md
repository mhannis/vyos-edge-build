# Edge router tuning and verification

This guide describes a bare-metal test on two Edge 680 routers and one Edge 3400. It covers the R9 hub, one R9 branch and one R8 branch retained for comparison. Interface names are specific to this lab. Map the ports by PCI device and link before using the examples. The production design has 1 Gb/s branch LANs and a 5 Gb/s internet service on a 10 GbE hub handoff. The faster lab links intentionally expose bottlenecks that those two branch LANs alone cannot reproduce.

## What controls each setting

| Layer | Where it lives | What survives |
|---|---|---|
| VyOS | Saved configuration including kernel reservations and NIC queue overrides | Persists with the saved config. Review for syntax changes before upgrading. |
| Generated VPP settings | VPP configuration generated from the VyOS settings and platform defaults | Recalculated on commit or boot. Check the result instead of copying the generated file. |
| Custom package | Model-specific [680](kit/src/680) and [3400](kit/src/3400) service drop-ins, startup plugins and compiled code | Included in the custom image. A stock upgrade cannot be assumed to retain them. |
| Runtime state | RSS queue selections, inbound SA owners, memory pool totals and counters | Observe after each restart or rekey. These can vary. |
| ICX and traffic generator | Switch queue profiles, ESXi and Linux guest | Independent of the router images. Recheck after reboot. |

## Port and CPU reference

Each ring size is **per queue**. RX and TX mean receive and transmit as seen by the router. Worker numbers start at zero and are distinct from Linux CPU numbers.

| Router and port | Link | RX queues × descriptors | TX queues × descriptors | RX worker mapping |
|---|---:|---:|---:|---|
| 680 A WAN eth4 | 10G | 4 × 8,192 | 5 × 8,192 | 0, 1, 2, 3 |
| 680 B WAN eth4 | 10G | 4 × 1,024 | 5 × 8,192 | 0, 1, 2, 3 |
| Both 680 LAN eth5 | 10G | 4 × 1,024 | 5 × 1,024 | 0, 0, 0, 0 |
| 3400 WAN eth5 | 10G | 3 × 8,192 | 4 × 8,192 | 0, 1, 2 |
| 3400 LAN eth6 | 25G | 3 × 1,024 | 4 × 1,024 | 2, 2, 2 |

| Setting | 680 A | 680 B | 3400 | Reason or tradeoff |
|---|---:|---:|---:|---|
| Linux CPU isolation | 8–15 | 8–15 | 4–7 | Reserve CPUs for polling and leave capacity for Linux, IKE and services. Isolation and worker count are different. |
| VPP main CPU | 8 | 8 | 4 | Handles control work separately from forwarding. |
| VPP worker CPUs | 9–12 | 9–12 | 5–7 | Match four or three QAT assignments and the corresponding NIC queues. |
| 2 MiB hugepages | 2,048 | 2,048 | 2,048 | 4 GiB reserved per appliance. Check available pages before increasing queues or assigning other workloads. |
| Generated buffers per NUMA node | 210,560 | 138,880 | 163,840 | Automatic allocation grows with descriptor demand. Do not pin totals from a different profile. |
| Observed pool total | 210,641 | 139,308 | 164,484 | Runtime values include allocator rounding. Check free buffers under load. |
| Outbound encryption worker | 0 | 0 | 2 | Keep LAN input and outbound SA ownership together, reducing cross-worker handoffs. Concentration can limit ordinary LAN forwarding. |

The X553 branch WAN advertises a maximum of 8,192 descriptors. Raising four rings from 1,024 to 8,192 adds 28,672 entries. The observed pool grew by 71,333 buffers. The TX configuration, queue count, worker assignment and physical MTU were unchanged. Only A was changed. The new RX depth is a saved CLI override and is not silently applied to a new 680 by the R9 ISO.

## Saved VyOS settings

Collect the previous values first. VyOS settings belong in configuration mode. Run commit, then save only after reviewing the candidate. Do not apply the other model’s settings. The following are excerpts for an already provisioned router. They omit site identity, addresses, ACLs, peer authentication and routing. The unsupported-NIC option is an explicit support exception in this lab. CPU isolation and hugepage changes require a planned reboot. A queue commit can restart VPP and interrupt forwarding.

### Edge 680

```vyos
set system option kernel cpu isolate-cpus '8-15'
set system option kernel memory hugepage-size 2M hugepage-count '2048'
set vpp settings allow-unsupported-nics
set vpp settings ipsec-acceleration
set vpp settings resource-allocation cpu-cores '5'
set vpp settings interface eth4 num-rx-queues '4'
set vpp settings interface eth4 num-tx-desc '8192'
set vpp settings interface eth5 num-rx-queues '4'
```

A alone also has the following line.

```vyos
set vpp settings interface eth4 num-rx-desc '8192'
```

### Edge 3400

```vyos
set system option kernel cpu isolate-cpus '4-7'
set system option kernel memory hugepage-size 2M hugepage-count '2048'
set vpp settings allow-unsupported-nics
set vpp settings ipsec-acceleration
set vpp settings resource-allocation cpu-cores '4'
set vpp settings interface eth5 num-rx-queues '3'
set vpp settings interface eth5 num-rx-desc '8192'
set vpp settings interface eth5 num-tx-desc '8192'
set vpp settings interface eth6 num-rx-queues '3'
```

CPU allocation includes the main CPU. The 680 runs five VPP CPUs out of eight isolated CPUs, while the hub uses all four isolated CPUs. These values were checked on the running profiles. Do not assume adjacent CPU numbers describe equivalent physical cores on different machines.

## Decisions and evidence

| Change | Why it was kept | What to check before carrying it forward |
|---|---|---|
| 8,192 WAN TX descriptors on all three | Smaller hub rings still recorded DPDK TX failures. At 8,192 the six hub trials showed none. After branch TX changes the corresponding six short runs had zero new TX failures on all three. | More buffering can increase latency. Compare TX error deltas and loaded p99. The branch intermediate depths were not independently swept. |
| 8,192 WAN RX descriptors on the 3400 | Accommodate bursts on the three WAN queues. R6 increased requested buffers per NUMA node from 110,080 to 163,840. | Hub receive misses stayed at zero in the R9 one-to-one runs. This cannot prevent ICX egress loss before traffic reaches the hub. |
| 8,192 WAN RX descriptors on A | With 1,024, the 3400-to-A tunnel packet deficit, fast retransmissions and A's cumulative receive misses all equaled 56,463. The larger ring buffered bursts on the single busy queue. | Both new receive windows had zero RX misses at lower throughput. Check the comparison below. Retain B as a control until explicitly changed. |
| 1,024 LAN RX and TX descriptors | Original LAN settings did not show the same failure in this test. | Revisit if LAN counters increase or VLAN mix changes. The 25G hub LAN is shared. |
| One LAN polling worker per router | Align with the active outbound SA owner. In the earlier six hub tests measured encryption handoff drops fell from 3,754 to zero. Earlier branch alignment removed observed replay and handoff drops in three short runs. | Test plaintext routing and other VLANs for contention on the selected core. Inbound ownership can change after rekey. |
| WAN queues distributed across workers | Allow distinct traffic flows to reach different polling cores. | The four inner TCP streams still presented one encrypted flow. All measured A WAN receives hit queue 0. More queues alone do not guarantee distribution. |
| Automatic packet pool sizing | Covers NIC rings and other in-flight work. | Sample total, available and cached buffers before and under load. On A, available buffers rose from 117,738 to 171,569 in the immediate before/after snapshots. No manual pool change was made. |

### R9 ring comparison

For each row one branch and the hub ran four uncapped BBR TCP streams over IPsec for 90 seconds, in one direction at a time. MTU 1500, no test-side MSS, pacing, rate, packet-size or window override. The branch B tunnel stayed established and carried no benchmark packets. The switch recorded zero discards throughout these five measurements.

| Direction | A WAN RX depth | TCP Gbps | Retransmits | Lost / sent probes | p99 RTT ms |
|---|---:|---:|---:|---:|---:|
| A to hub | 1,024 | 8.3566 | 2 | 0 / 8,881 | 4.94 |
| A to hub | 8,192 | 8.3414 | 0 | 0 / 8,953 | 4.89 |
| Hub to A | 1,024 | 8.3002 | 56,463 | 0 / 8,966 | 5.07 |
| Hub to A | 8,192 | 7.7049 | 0 | 0 / 8,962 | 4.47 |
| Hub to A repeat | 8,192 | 7.5635 | 1 | 0 / 8,976 | 4.41 |

The saved ring override was the only new configuration command. VyOS recalculated the pool when VPP restarted. Live before/after NIC samples showed zero missed receives and protected packet counts balanced in each new window. The one return retry coincided with a duplicate SACK and a reordering indication. No packet gap was measured. Direction toward the hub stayed within 0.2% of its previous throughput. Return throughput was 7.2% and 8.9% lower. This comparison does not prove the ring setting caused the throughput difference or that it resolves loss at the original 8.30 Gbps. Repeat alternating depths and compare intervals at matched offered load before claiming that.

### QAT and VPP startup

| Control | Setting and reason |
|---|---|
| Model and identity | The service checks the prepared appliance identity and reads its role. These files are outside the ISO. Use the package for the matching model. |
| PF and VFs | The 680 uses C3xxx with qat_c3xxx and qat_c3xxxvf. The 3400 uses C62x with qat_c62x and qat_c62xvf. The prepared profile exposes 16 VFs. The native initializer assigns four on the branch or three on the hub, matching QAT workers. See the model-specific devices.conf and [initialization patch](kit/src/05-qat-sriov.patch). |
| VF binding | Selected accelerator VFs use uio_pci_generic and exclusive local ownership. This lacks VFIO DMA isolation. The denylist remains intact. Never treat this configuration as isolation for untrusted tenants or guests. |
| NIC access | The lab uses the DPDK ixgbe path on X553 and mlx5 on ConnectX-4 Lx. Verify the actual PMD, network ports and PF separately. The unsupported-NIC exception has support consequences. |
| Active plugins | The VPP service binds the custom DPDK and linux_nl plugins in its own mount namespace. A checksum of the underlying distribution plugin can be misleading. Check the service PID as shown below. |
| Polling and buffers | Generated settings include poll-sleep-usec 0, no-multi-seg and 2 MiB pages. Busy polling trades CPU and power for response time. Single-buffer validation is qualified for this ESP layout only. VPP data area was 2,048 bytes on A. No jumbo qualification is implied. |
| Offloads | Both models reported RX IPv4 checksum offload and TX IPv4, TCP and UDP checksum offloads. The hub also reported outer IPv4 checksum offload. These are observed capabilities, not additional saved commands. |
| Crypto | Async IPsec enabled, DPDK cryptodev raw API active, four AES-GCM async handler entries verified, hardware request and response deltas checked independently. A loaded driver alone proves nothing about active acceleration. |
| Request validation | VPP guard enabled before forwarding tests. The PMD checks mapped ranges, queue shape and the formatted request. R9 counts validations per VF. Inspect errors separately from hardware completions. See [driver limits](driver/README.md). |

### IPsec, filtering and reload behavior

- **Encapsulation.** IKEv2, AES-256, SHA-256, DH group 19, IKE lifetime 28,800 seconds. ESP tunnel mode uses aes256gcm128, PFS group 19, lifetime 3,600 seconds. Forced UDP encapsulation uses 4500. These are the peers' tested settings. Use compatible proposals at both ends.
- **Packet sizing.** MTU 1500 on physical links and tester endpoints. VPP clamps IPv4 TCP MSS to 1398 on tunnel input and output, leaving headroom for ESP and UDP. Sampled TCP senders reported 1386 after options. This is not a universal MSS for other encapsulations, IPv6 or UDP. Check path MTU and fragmentation separately.
- **Rekey.** Keep anti-replay enabled. No enlarged replay window was required for this run. The lifetime patch preserves installation and first-use times. Policy replacement, worker affinity and inbound SA updates preserve the appropriate old and new associations during overlap. The short 35-second CHILD_SA lifetime belongs only to earlier stress tests. No SA rotated in these R9 measurement windows.
- **Filter binding.** The compiled client applies the retained snapshot during the lab ACL commit. The timer override starts refresh after five minutes and schedules it five minutes after inactivity. The snapshot had 10,003 entries in 13 pages. Guard the expected input binding and verify a permitted destination plus denied IPv4 and IPv6 probes. This is a lab input-only filtering profile. It is not a general replacement for all DNS, local, transit or egress policies.
- **Failure behavior.** A missing initial usable feed keeps a deny guard in the supported binding path. A rejected update preserves the accepted snapshot. Check the [feed rules](kit/src/list.go) for size, age, exclusions and format checks. The Go refresher is independent of the VyOS configuration interpreter. No custom Python process is needed on the router for polling or renewal.

## Switch and traffic-generator settings

These settings describe the isolated test equipment. Keep them out of the router configuration.

| Equipment | Kept setting | Why it matters |
|---|---|---|
| ICX 7650 | 3400 WAN 10G, LAN 25G. Both branches use dedicated 10G ports. No switch or test rate cap. | Two branches can offer bursts larger than the shared WAN output can absorb. One sender removes that fan-in. |
| ICX WAN egress | Local profile vywan8, queue 0 share 2/3 of shared buffers, queues 1–7 each 1/16. Tester-facing ports use vyburst6 with queue 0 at 1/3. | Headroom for bursts. Shares limit access to a shared pool, not link rates. Larger shares can affect neighbors. Two-site R8 tests still lost 33,124 and 49,327 packets at that queue. The ICX settings were left in running configuration. Verify after a reboot before comparing data. |
| ESXi host | Two separate 10G traffic paths. Six configured VM CPUs, normal shares, no reservation or limit. | Keeps opposing tester paths separate. Check physical NIC RX miss deltas and VM scheduling readiness. |
| Linux test guest | Four online vCPUs, CPUs 0–3. Six queues per VMXNET3 test adapter with RSS targeting 0–3. Three adapters and 18 RX queues in total. | Leaves host scheduling room. Recheck RSS after adapter resets. The guest service restores online CPUs on stop. |
| VMXNET3 | LRO on, both RX rings at 4,096 entries, RX coalescing 64 µs. | Reduces receive CPU cost and out-of-buffer events. Verify using ethtool and queue statistics. Aggregation affects software packet counts. |
| Measurement | iperf3 TCP BBR, four streams per active site, no target rate, one direction at a time, 90 seconds, approximately 100 numbered probes per second. | Four streams expose contention that a one-stream test can miss. The guest, NICs and sender congestion control can all limit throughput. |

The experimental 4 Gb/s target was applied at the test application only and later removed. Application pacing reduced WAN drops to 4,737 but did not eliminate them. A socket pacing attempt did not enforce the requested cap. Neither run is a reference for uncapped performance.

## Verification checklist

1. Record versions, previous boot selection and saved configuration. Keep console access. Compare the active and saved configuration before editing. Confirm the management interface is separate from the test WAN.
2. Record ring depths and free buffers. Apply a single change during a maintenance window. In this test we stopped strongSwan on A, committed and saved the one WAN RX line, then restarted strongSwan on A. VPP reloads can leave Linux SAs installed before VPP bindings are ready.
3. Verify the interface speeds, MTUs, hardware queue depths and worker ownership. Check protected routes, actual traffic, IPv4 and IPv6 ACL behavior, management and DNS. An established IKE session does not guarantee forwarding.
4. Take paired before and after snapshots, including switch ports, VPP, QAT, the tester and the guest. Count each drop at its first observed point. The NIC's rx missed, rx_missed_errors and priority drop values can describe the same events. Never add them together.
5. For each direction, compare sender tunnel TX to peer tunnel RX, then compare the gap with ICX egress discards and receiver misses. Check firmware requests against responses on each appliance. Opposite endpoints count the same protected packet twice. Keep control probes outside the load accounting window.
6. Confirm no unexpected rekey, process restart, replay, fragmentation or loss of ACL bindings. A clean 90-second window does not qualify automatic rekeys or long-term memory stability.

Read-only operational checks on a prepared VyOS router follow. Substitute the actual WAN interface on the hub.

```sh
show version
show system image
sudo vppctl show hardware-interfaces eth4
sudo vppctl show interface
sudo vppctl show buffers
sudo vppctl show threads
sudo vppctl show interface rx-placement
sudo vppctl show interface tcp-mss-clamp
sudo vppctl show cryptodev assignment
sudo vppctl show edge qat guard
sudo vppctl show edge qat pmd
sudo sh -c 'cat /sys/kernel/debug/qat_*/fw_counters'
sudo vppctl show edge ipsec punts
sudo vppctl show errors
sudo vppctl show acl-plugin interface
sudo systemctl is-active vpp strongswan qatlab-ipfeed.timer
sudo /var/lib/native-vpp-r2/lab-feed check
cat /sys/devices/system/cpu/isolated
grep HugePages_ /proc/meminfo
pid=$(systemctl show vpp -p MainPID --value)
sudo sha256sum "/proc/$pid/root/usr/lib/x86_64-linux-gnu/vpp_plugins/dpdk_plugin.so"
```

Check the digest against [the driver lock](driver/plugin.sha256) for the **running release**. Require guard-active and raw-api equal to one. A growing validated count indicates requests reached the driver. Independently read QAT firmware requests, responses and RAS counters on the correct physical device. Startup messages alone cannot prove hardware use.

### Rollback

To restore A's previous default receive depth on this R9 base, first confirm the saved setting exists. With the traffic generator idle, plan for the same VPP and IPsec interruption. Change only the WAN override.

```vyos
configure
delete vpp settings interface eth4 num-rx-desc
commit
save
exit
```

Verify 1,024 descriptors on each WAN RX queue, five TX queues at 8,192 and both directions of protected forwarding. If the updated image itself fails, use the previously verified boot image and its matching saved configuration via the console. Do not mix plugins across VPP ABIs. Recheck peer state, feed and management after rollback. For switch rollback restore the previous per-port binding. For the tester restore the prior per-NIC aggregation, queue and RSS settings and online CPUs independently. Avoid a switch-wide save or host-wide tuning as a side effect.

## Maintaining the profile

Track [driver source and tests](driver/README.md), [upstream status](UPSTREAM.md) and the corresponding image manifests together. Record every change with the prior value, exact command, generated value, reason, test window, counter deltas, decision and rollback. Retest after kernel, firmware, VPP, DPDK or VyOS changes. Re-run both one-to-one and two-to-one load tests. Include automatic rekey and soak qualification before deployment. The included options describe this qualification only. No production migration or automatic deployment is implied.

OpenAI Codex assisted with the lab changes, test harness and documentation.
