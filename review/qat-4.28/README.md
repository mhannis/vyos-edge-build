# Intel QAT Linux transport initialization candidate

**Review only. Excluded from R9, the image builder and the live routers.** This patch concerns bank allocation in the Linux physical function driver. Packet submission for the Edge profile is handled by a separate DPDK driver.

In Intel QAT Linux 4.28.0-00004, the transport pointer used during error cleanup is read before the helper creates the transport. If a later bank fails, that bank handles its own partial allocations. Previously completed banks still own ring arrays, transmit counters and debug entries. The [candidate](transport.patch) reads the current transport on the failure path and calls the existing bank cleanup routine in reverse order for completed banks only. It preserves the error return, reset bypass and successful startup. It leaves normal teardown and the device access model unchanged.

## Reproduce offline

Use the [Intel source archive](https://downloadmirror.intel.com/852035/QAT.L.4.28.0-00004.tar.gz) with SHA-256 `0ac77429774c6571cff48cc6ddb0d1a44b2696612ddc89e9f5c563d0350eb716`. Run in Linux with Python 3, Git, GCC, AddressSanitizer and UndefinedBehaviorSanitizer.

```sh
python3 test.py /path/to/unpacked/source
```

The argument is the directory containing quickassist. The test pins the hash of adf_transport.c and applies the patch in a temporary copy. It compiles the original bank, transport creation and teardown functions with userspace substitutes for allocation, debug entry registration, hardware and reset state. The fixture checks 793 scenarios and a reset bypass. Every allocation or registration position fails in turn. It checks reverse cleanup, error propagation, zero outstanding resources, idempotent teardown and normal success. It does not exercise kernel concurrency, real hardware, error-pointer semantics of the kernel debug API or live resets. The next gates are a matching kernel build and isolated driver lifecycle qualification. There is no evidence of a steady-state forwarding leak from this path.

The patch follows the source file's BSD-3-Clause OR GPL-2.0-only license. Original source copyright 2014–2021 Intel Corporation. The new fixture and test script use BSD-3-Clause. OpenAI Codex assisted with the patch and tests.
