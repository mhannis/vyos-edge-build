# Edge 680 and 3400 tuning results

> The two 680s delivered 8.82 and 8.70 Gb/s toward the 3400. The hub sent 7.87 and 7.84 Gb/s back. Only two TCP retransmissions remained across six one-minute tests.

## R16 encrypted TCP at MTU 1500

| Traffic path | Runs | Gb/s | Retries | p99 ms | Max ms |
|---|---|---|---|---|---|
| 680 A to 3400 | 2 | 8.82 | 0 | 4.52 | 34.7 |
| 3400 to 680 A | 1 | 7.87 | 0 | 3.96 | 9.07 |
| 680 B to 3400 | 2 | 8.70 | 2 | 5.10 | 47.3 |
| 3400 to 680 B | 1 | 7.84 | 0 | 4.96 | 44.3 |

Each run used one tunnel in one direction, four uncapped BBR streams and 16 KiB application writes. Every path includes the 3400. The table averages throughput and per-run p99 round-trip times, sums retries and takes the worst observed RTT. Adding the two branches would overstate tested capacity.

## What the counters showed

- All 36,209 protected probes returned. Just 30 exceeded 10 ms (0.083%). A 47.3 ms peak on B remains relevant for latency-sensitive traffic.
- Switch discards, monitored receive misses, replay drops, fragmentation, TCP timeouts and DPDK transmit failures stayed at zero. One guest TX-full event was recorded. Two duplicate SACKs cannot establish why TCP retried.
- Hardware QAT recorded 572,454,622 completions summed across both ends. Both encryption and decryption contribute to that number.

## Scope and version

These measurements used the custom R16 bare-metal images dated 22 December 2026 and the final 24 December lab configuration. The public builder still reproduces R9. R16 adds native startup, worker and rekey changes. Applying the configuration alone cannot reproduce this result on a stock image.

[Per-run CSV](https://github.com/mhannis/vyos-edge-build/blob/main/docs/r16-results.csv)  /  [Saved configuration excerpts](https://github.com/mhannis/vyos-1x/tree/main/docs/r16)  /  [Earlier R9 guide](https://github.com/mhannis/vyos-edge-build/blob/main/TUNING-R9.md)

# Port layout and CPU reservations

> Read each entry as queues x descriptors per queue. A receive queue has a worker that polls it. A transmit queue belongs to a sending thread. A worker number is a VPP index, separate from a Linux CPU number.

## Effective DPDK settings

| Router port | Link | RX | TX | RX workers in queue order |
|---|---|---|---|---|
| 680 A WAN eth4 | 10G | 4 x 8192 | 5 x 8192 | 2, 2, 2, 2 |
| 680 A LAN eth5 | 10G | 4 x 4096 | 5 x 1024 | 0, 0, 0, 0 |
| 680 B WAN eth4 | 10G | 4 x 8192 | 5 x 8192 | 2, 2, 2, 2 |
| 680 B LAN eth5 | 10G | 4 x 4096 | 5 x 1024 | 0, 0, 0, 0 |
| 3400 WAN eth5 | 10G | 3 x 8192 | 4 x 8192 | 0, 1, 2 |
| 3400 LAN eth6 | 25G | 3 x 4096 | 4 x 1024 | 2, 1, 2 |

## Core and memory allocation

| Parameter | Both 680s | 3400 |
|---|---|---|
| CPU and ports | Atom C3958, Intel X553 | Xeon D-2145NT, ConnectX-4 Lx |
| Isolated CPUs | 8-15 | 4-7 |
| VPP allocation | Main 8, workers 9-12 | Main 4, workers 5-7 |
| 2 MiB hugepages | 2048 pages, 4 GiB | 3072 pages, 6 GiB |
| VPP buffers | 241,280 calculated, 241,691 live | 186,880 calculated, 187,143 live |

## Why queue counts differ

The 680 allocates four forwarding workers. The 3400 has three in its reserved CPU set. Another RX queue on the hub would share those workers. More queues alone cannot split one encrypted flow. The CPU isolation mask can reserve more CPUs than VPP uses.

The main thread also transmits control traffic. One TX queue per thread avoids sharing a locked queue between the main thread and a worker. The generated counts are five and four. LAN TX remained at 1024 because the measured LAN loss was on receive.

# Saved VyOS settings

> These are tuning excerpts. Confirm model, console access, port mapping and the bootable fallback image before applying any line. The unsupported NIC option carries support risk. CPU isolation and hugepage changes require a reboot.

## Edge 680 A and 680 B

~~~text
set system option kernel cpu isolate-cpus '8-15'
set system option kernel memory hugepage-size 2M hugepage-count '2048'
set vpp settings allow-unsupported-nics
set vpp settings interface eth4 num-rx-desc '8192'
set vpp settings interface eth4 num-rx-queues '4'
set vpp settings interface eth4 num-tx-desc '8192'
set vpp settings interface eth5 num-rx-desc '4096'
set vpp settings interface eth5 num-rx-queues '4'
set vpp settings ipsec-acceleration
set vpp settings resource-allocation cpu-cores '5'
~~~

## Edge 3400

~~~text
set system option kernel cpu isolate-cpus '4-7'
set system option kernel memory hugepage-size 2M hugepage-count '3072'
set vpp settings allow-unsupported-nics
set vpp settings interface eth5 num-rx-desc '8192'
set vpp settings interface eth5 num-rx-queues '3'
set vpp settings interface eth5 num-tx-desc '8192'
set vpp settings interface eth6 num-rx-desc '4096'
set vpp settings interface eth6 num-rx-queues '3'
set vpp settings ipsec-acceleration
set vpp settings resource-allocation cpu-cores '4'
~~~

## What a configuration export contains

Both saved 680 excerpts matched. All three running configurations matched their saved copies. TX queue counts and LAN TX depth came from generated defaults. The physical IP MTU was 1500. Verify those values again on any newer build.

A complete deployment also needs the matching image, local role and steering data, protected VPN credentials, routes, filtering and independent management. Keep those inputs in a private backup. Never paste a complete operational export into a public repository.

# Choosing the ring depths

> The goal was enough space for bursts with low delay. Extra RAM makes deeper rings possible. Once the receiver falls behind, those rings can also hold more work in front of a latency-sensitive packet.

## Which change addressed which counter

| Decision | What prompted it | Tradeoff |
|---|---|---|
| WAN TX 8192 | Shorter transmit rings had DPDK send failures during bursts. | Keep a queue per sending thread. Check send failures and latency together. |
| WAN RX 8192 | Earlier 1024-depth testing on A saw 56,463 receive misses. The larger rings absorbed bursts on the busy queue. | At 10 Gb/s, 8192 full 1500-byte packets represent about 9.83 ms of traffic before overhead. An empty ring adds no such delay. |
| 680 LAN RX 4096 | Moving from 1024 cleared 3398 LAN misses in the comparison. | Mean p99 rose from 8.00 to 9.58 ms before tester placement was tuned. |
| 3400 LAN RX 4096 | The 25G LAN can deliver short bursts faster than the 10G WAN can drain them. | Keep 6 GiB of hugepages for headroom. The deeper trial had a longer latency tail. |

## Why the 3400 stopped at 4096

Earlier R12 trials used both branches at once with two 450 Mb/s streams per direction per site, three 45-second samples per depth and 6 GiB of hugepages. This is a controlled comparison at a different load from the final R16 run.

| LAN RX | Hub send retries | A p99 ms | B p99 ms | Over 10 ms | Max ms |
|---|---|---|---|---|---|
| 4096 | 278 | 3.61 | 4.30 | 21 | 19.2 |
| 8192 | 169 | 3.52 | 4.66 | 28 | 25.2 |

The deeper ring reduced hub send retries, but more probes exceeded 10 ms. The p99 values are medians across the three windows. The latency preference favored 4096.

## Recalculate memory after any change

Add all port descriptors and 256 cache entries per VPP thread. Multiply by 2.5 with a floor of 16,384 buffers. Observed totals include allocation rounding. Each buffer occupied 2496 bytes. Allow separately for rings, plugins and other hugepage consumers.

# Worker placement and rekeys

> The aim is to process each packet on the worker that owns its IPsec security association (SA). A different receive worker would have to hand it off, adding queue pressure even when other CPUs look idle.

## How each peer reaches its worker

| Local router | WAN receive and decrypt | LAN receive and encrypt |
|---|---|---|
| 680 A and B | All eth4 queues poll on worker 2. New inbound SAs use 2. | All eth5 queues poll on worker 0. New outbound SAs use 0. |
| 3400 for A | NAT-T on eth5 to queue 0, worker 0 | Branch destination on eth6 to queue 2, worker 2 |
| 3400 for B | NAT-T on eth5 to queue 1, worker 1 | Branch destination on eth6 to queue 1, worker 1 |

Both 680s use the same image and a whole-port policy. Even when receive-side scaling (RSS) changes the queue, the worker stays the same. Ordinary traffic on these ports concentrates too. Re-evaluate this choice if a branch adds peers or heavy cleartext traffic.

On the 3400, the mlx5 driver directs matching traffic into a queue. VPP assigns that queue and the SA to workers. The four rules in the protected local steering file match UDP 4500 outer endpoints or a branch destination prefix. Queue selection preserves ACL, routing and ESP processing. Confirm all four rules after a port restart or MAC change.

## What R16 changes

Earlier versions could lose forwarding when an SA retired. R16 preserves a valid outgoing SA during overlap, switches only to an unambiguous eligible replacement and retains explicit worker assignments. Once the final selector disappears, a later SA event alone cannot restore protection. This avoids reactivating a withdrawn policy.

## Separate automatic rekey qualification

Both tunnels carried bidirectional traffic together for 135 seconds with shortened timers. Each side confirmed five rotations for A and five for B. Workers matched on all ten. All 10,023 A probes and 9,839 B probes returned. TCP still retried in this earlier setup.

The final configuration restored a 3600-second hard lifetime. The final performance tests used normal timers. They do not establish day-long reliability or exercise five rotations at normal intervals.

# Hardware crypto and packet sizing

> A loaded module proves very little about actual offload. Match the expected accelerator, check the worker assignments and measure firmware request and completion deltas while protected traffic flows.

## Native startup on the prepared lab images

| Parameter | Edge 680 A and B | Edge 3400 |
|---|---|---|
| QAT family | C3xxx, qat_c3xxx | C62x, qat_c62x |
| Active engines | 6 | 8 |
| Virtual functions | 16 exposed, 4 assigned | 16 exposed, 3 assigned |
| VPP use | One per worker, 4 total | One per worker, 3 total |

The native readiness check validates device identity, starts a confirmed down device once and polls at 250 ms intervals within a 25-second deadline. A missing or unhealthy device stops VPP startup. Inspect the journal before retrying. Automatic software fallback has not been qualified.

Selected VFs use uio_pci_generic on dedicated bare metal. UIO lacks VFIO DMA isolation. The VFIO denylist remains intact. Treat the accelerator and every process with device access as trusted. This setup is unsuitable for untrusted tenant devices.

## Encrypted path

- VPP used asynchronous AES-256-GCM through the DPDK cryptodev raw API. Require the active guard, increasing validated operations, matching QAT request and response deltas and no new RAS errors.
- ESP used NAT traversal over UDP 4500 with anti-replay enabled. Preserve the 1500-byte physical and guest MTU. The IPv4 tunnel clamps TCP MSS to 1398 in both directions. Observed TCP payload was 1386 bytes with options. The 16 KiB application write is segmented into many packets.
- Recalculate overhead and test path MTU for different proposals, UDP or IPv6. Check for fragmentation and verify that required ICMP messages pass.

## Filtering and persistence

The Go feed refresher runs from qatlab-ipfeed.timer. Each router reported 13 active pages and 10,003 entries at verification. Preserve base rules. A rejected refresh retains the accepted snapshot. A missing initial feed should keep the deny guard in place. Verify both permit and deny cases after an upgrade.

# Switch and tester setup

> A packet can reach the switch and still disappear before the guest sees it. Keep the switch profile fixed. Check physical NIC, virtual switch, guest and router counters over the same window.

## Saved ICX 7650 settings

| Egress | Queue 0 share | Why |
|---|---|---|
| Three tester links | vyburst6, level 6, 1/3 | Absorb bursts on the 10G tester links, including the hub receiver. |
| Hub WAN | vywan8, level 8, 2/3 | Allow a larger burst when traffic converges toward the hub WAN. |

Queues 1-7 retained 1/16 each. These fractions control access to shared buffer space. They reserve no bandwidth and impose no rate cap. Running and startup configurations matched after save. No switch reboot was needed. Monitor adjacent ports for displaced losses.

## Two Xeon D-1528 ESXi testers

| Layer | Branch tester | Hub tester |
|---|---|---|
| Physical NIC | Two 10G paths, RX 8192, TX 1024 | 10G receiver, RX 4096, TX 1024 |
| Guest CPUs | Six assigned, CPUs 0-3 online | All six online, workload on 0-3 |
| Test adapters | Two VMXNET3 adapters | One temporary VMXNET3 adapter |
| Interrupt targets | Queues 0-5 to CPUs 0,1,2,3,0,1 | Queues 0-5 to CPUs 0,1,2,3,0,1 |

Both hosts used Balanced power management. RSS targeted queues 0-3. The guest receive profile used 4096 entries on both RX rings, branch TX 512, 64 microseconds of receive coalescing and LRO. The jumbo ring setting describes a VMXNET3 buffer pool. It leaves the link MTU at 1500.

## Reproduce the temporary placement

Record each test NIC's current interrupts and CPU masks. Match vectors by adapter and queue. Bind the four active RX queues to distinct CPUs. Keep the iperf3 processes and probes on CPUs 0-3. Verify effective placement with interrupt deltas during traffic. An idle vector can retain an earlier effective CPU.

The paired runner restored temporary masks and removed the temporary hub adapter. The measured affinity is scoped to the test. Leave management adapters and host-wide CPU policy unchanged.

# Where the retries went

> The largest improvement came from fixing receive capacity outside the routers. The remaining two retries give no reliable basis for assigning a single cause to the sender, switch or IPsec software.

## Three successive changes

Each comparison below covers four matched 60-second uploads, two per branch. Counts are totals within that comparison. Successive changes keep the preceding fixes. The final six-window test includes reverse runs as well.

| Change | Counter before and after | What the comparison showed |
|---|---|---|
| Hub tester switch egress to vyburst6 | UC0 discards 26,201 to 0 | The switch stopped dropping. The receiving host still missed 94,310 packets. |
| Hub physical RX 1024 to 4096 | Host misses 94,310 to 0 | TCP retries fell from 94,414 to 3409. Mean p99 rose from 6.16 to 8.00 ms. |
| Both 680 LAN RX 1024 to 4096 | LAN misses 3398 to 0 | TCP retries fell from 3409 to 6. Throughput moved from 8.66 to 8.54 Gb/s. |

## Reducing latency after the ring changes

Six matched windows per profile. Throughput and p99 are arithmetic means across windows. Counts are totals. The maximum is the single highest RTT.

| Tester profile | Gb/s | p99 ms | Max ms | Over 10 ms | Retries |
|---|---|---|---|---|---|
| Baseline | 8.34 | 8.33 | 93.6 | 252 | 7 |
| High power trial | 8.26 | 7.48 | 88.9 | 201 | 9 |
| Hub placement | 8.42 | 4.96 | 44.7 | 29 | 4 |
| Both testers | 8.46 | 4.69 | 47.3 | 30 | 2 |

The hub-side placement delivered most of the improvement. During receive tests, mean hub vCPU ready time fell from 14.47% to 1.42% with both testers tuned. Ready time measures a runnable vCPU waiting to run. Twenty-second host samples cannot identify the cause of a particular millisecond spike.

The second placement change gave a small mean improvement. The maximum rose slightly and the sample is short. Repeat the same sequence before attributing small differences to a specific change.

# Repeat the six measurements

> Keep one tunnel under benchmark load at a time. Leave the other established. Both paths share a 10G hub WAN. The 25G link is on the hub LAN.

## Final windows in execution order

| Traffic path | Gb/s | Retries | p50 ms | p99 ms | Over 10 ms |
|---|---|---|---|---|---|
| 680 B to 3400 | 8.5956 | 1 | 1.75 | 5.18 | 11 |
| 3400 to 680 B | 7.8449 | 0 | 1.74 | 4.96 | 6 |
| 680 A to 3400 | 8.8134 | 0 | 1.85 | 4.72 | 7 |
| 3400 to 680 A | 7.8719 | 0 | 1.65 | 3.96 | 0 |
| 680 A to 3400 | 8.8252 | 0 | 1.74 | 4.32 | 3 |
| 680 B to 3400 | 8.807 | 1 | 2.38 | 5.02 | 3 |

Use the same two endpoints, a 60-second interval and four TCP streams with BBR in each window. Use 16 KiB writes, no explicit bandwidth target, pacing override or forced sender MSS. Run protected round-trip probes from the hub side throughout. Confirm no shaping and record both the requested and measured MSS.

## Before and after each window

- Snapshot switch UC0 and all-queue drops, physical receive misses, virtual port drops, guest ring events, TCP counters, router NIC errors, VPP handoffs, ESP errors and QAT completions. Subtract the same counters from the same devices. Avoid adding aliases of a single NIC miss.
- Confirm the inactive peer stays established. If an SA changes while collecting a snapshot, re-read both ends and confirm consistent ownership. Fail the check on persistent disagreement.
- Stop on lost protection, unexplained cleartext routing, a persistent missing SA, new hardware errors or management loss. Record failed windows separately. Restore temporary ACLs, guest adapters and CPU masks on exit.

## Reading the numbers

The [CSV](https://github.com/mhannis/vyos-edge-build/blob/main/docs/r16-results.csv) includes p99.9, maximum latency, decimal GB, retransmissions per GB and per-window checks. A retry is a TCP event. It cannot by itself identify a dropped packet. Do not combine these windows with simultaneous-tunnel runs or rate-limited production simulations.

# Verification and rollback

> A VyOS configuration backup covers only part of this setup. Keep each model's previous image, saved configuration, local identity, protected steering file, feed state and console recovery instructions together.

## Read-only checks on each router

~~~text
sudo vppctl show threads
sudo vppctl show hardware-interfaces
sudo vppctl show interface rx-placement
sudo vppctl show buffers
sudo vppctl show interface tcp-mss-clamp
sudo vppctl show ipsec protect
sudo vppctl show cryptodev assignment
sudo vppctl show crypto handlers
sudo vppctl show edge qat guard
sudo vppctl show edge qat pmd
sudo systemctl is-active vpp strongswan qatlab-ipfeed.timer
sudo /var/lib/native-vpp-r2/lab-feed check
~~~

On the 3400 also run sudo vppctl show edge rx steering. Require four installed rules. Compare CPU isolation and HugePages_Total with the saved settings. Verify guard-active and raw-api equal 1. Use the physical device's debugfs firmware counters before and after traffic. Keep raw operational output private.

## After a reboot, upgrade or peer replacement

| Check | Acceptance |
|---|---|
| Image and CPU | Verify the model and image digest. Check CPU isolation, VPP thread IDs and buffer totals. Avoid mixing plugins built for different VPP versions. |
| Interfaces | Verify link speeds, MTU, queue counts, ring depths and polling workers on both ports. Check route, ACL and management reachability. |
| IPsec and QAT | Verify new inbound and outbound SAs, worker ownership and protected traffic on both peers. Confirm firmware activity and anti-replay. |
| Recovery | If the checks fail, isolate the affected path and use the console to boot the previous verified image with its matching configuration. Recheck policy and management before restoring traffic. |

Keep the ICX profiles fixed during router rollback. Recheck tester settings independently. Requalify the native plugins, accelerator startup and feed behavior on every new base image.
