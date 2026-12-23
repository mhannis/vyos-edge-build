# DPDK QAT queue setup review series

These unsigned review diffs apply in order to [DPDK ddb3b0c](https://github.com/DPDK/dpdk/blob/ddb3b0c47d172d951b1b3660e8acd754a6a92eb0/drivers/common/qat/qat_qp.c), the checked 27.03.0-rc0 development snapshot. The reviewed file blob is fe28cb160d7a8ec49e4deaff4445727e953005aa. No files in this directory are applied by the image builder.

| Patch | Scope | Evidence to include |
|---|---|---|
| [01](01-queue-ownership.patch) | Unwind a failed queue pair setup in reverse order. Track new ring and pool allocations separately from existing names. Return only the acquired prefix of cookies. | Verify failures during cookie acquisition, either reserve, validation and pool creation. Confirm borrowed resources survive. |
| [02](02-propagate-setup-error.patch) | Propagate the return status of the register setup helper before publishing the queue. | Confirm a missing setup callback leaves the output untouched and frees new objects. |
| [03](03-check-transport-and-pool.patch) | Check transport mapping and cookie capacity before use. | Cover absent mapping and undersized reused pool. Split further if requested. |

Each stage compiled the common QAT queue object on Linux x86-64. The combined series passed 1,096 in-memory cases with the [test runner](../../driver/test-queue.py) and [fixture](../../driver/test-queue.inc) adjusted for the current PCI driver structure. The lab's R9 binary uses the separately pinned DPDK 25.07 patch. These results do not constitute a full DPDK build, upstream test-suite run or hardware qualification of main.

## Replay on a clean development checkout

Save the absolute path of this folder in REVIEW, use a disposable DPDK checkout at the revision above, and configure a Linux build directory named b2 with the common/qat and crypto/qat drivers enabled. Use Meson and Ninja with the normal DPDK dependencies. These commands assume the repository root of that DPDK checkout.

```bash
set -eu
test "$(git rev-parse HEAD)" = ddb3b0c47d172d951b1b3660e8acd754a6a92eb0
test -z "$(git status --porcelain --untracked-files=no)"
obj=$(ninja -C b2 -t targets all | awk -F: '/qat_qp.c.o:/{print $1;exit}')
test -n "$obj"
for change in "$REVIEW"/0*.patch; do
  git apply --check "$change"
  git apply "$change"
  ninja -C b2 "$obj"
done
fixture=$(mktemp -d)
cp "$REVIEW"/../../driver/test-queue.{py,inc} "$fixture/"
sed -i 's/pci.driver = \&driver;/pci.device.driver = \&driver.driver;/' "$fixture/test-queue.inc"
python3 "$fixture/test-queue.py" "$PWD"
```

## Before submission

Rebase against the current tree and check the list for work already in flight. Reconfirm pool and ring ownership for all supported services and multi-process consumers. Convert the fixture to a community-appropriate regression test. Identify introducing commits for Fixes tags, run the DPDK build matrix and patch checks, and arrange a human review and DCO sign-off. Follow the [DPDK contribution process](https://doc.dpdk.org/guides/contributing/patches.html) and current MAINTAINERS. Route to the Intel QuickAssist maintainers with the development list copied. No external submission, sign-off or upstream acceptance is represented by these files.

The patches follow the original DPDK source license, [BSD-3-Clause](LICENSE.BSD). Copyright (c) 2015-2022 Intel Corporation. OpenAI Codex assisted with the code, tests and documentation.
