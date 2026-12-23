/* SPDX-License-Identifier: BSD-3-Clause */
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <errno.h>
#include <string.h>
typedef uint8_t u8;
typedef uint32_t u32;
typedef int atomic_t;

struct adf_etr_ring_data { atomic_t *inflights; };
struct adf_etr_bank_data {
	int bank_number, lock, irq_coalesc_timer;
	unsigned ring_mask;
	void *csr_addr;
	struct adf_accel_dev *accel_dev;
	struct adf_etr_ring_data *rings;
};
struct adf_etr_data { struct adf_etr_bank_data *banks; void *debug; };
struct adf_hw_device_data {
	unsigned num_rings_per_bank, tx_rings_mask, tx_rx_gap;
	int (*get_etr_bar_id)(struct adf_hw_device_data *);
};
struct adf_accel_dev {
	struct adf_hw_device_data *hw_device;
	struct adf_etr_data *transport;
	struct { struct { void *virt_addr; } pci_bars[1]; } accel_pci_dev;
};
static int attempts, fail_at, live, debug_entries, resetting, banks, published;
static int bar_id(struct adf_hw_device_data *hw) { return 0; }
static void *reserve(size_t size)
{
	if (++attempts == fail_at)
		return NULL;
	void *p = calloc(1,size);
	assert(p);
	live++;
	return p;
}
static void release(void *p)
{
	if (p) {
		assert(live > 0);
		--live;
		free(p);
	}
}
static void *new_debug(void)
{
	if (++attempts == fail_at)
		return NULL;
	++debug_entries;
	return &debug_entries;
}
static int adf_bank_debugfs_add(struct adf_etr_bank_data *b)
{
	if (!new_debug())
		return -ENOMEM;
	assert(b->bank_number == published++);
	return 0;
}
static void adf_bank_debugfs_rm(struct adf_etr_bank_data *b)
{
	if (fail_at)
		assert(b->bank_number == published - 1);
	--published;
	assert(--debug_entries >= 1);
}
#define __iomem
#define GET_MAX_BANKS(dev) banks
#define adf_devmgr_in_reset(dev) resetting
#define kzalloc_node(size, flags, node) reserve(size)
#define kfree release
#define debugfs_create_dir(name,parent) new_debug()
#define debugfs_remove(p) assert((p) && --debug_entries == 0)
#define dev_err(...) ((void)0)
#define spin_lock_init(...) ((void)0)
#define adf_get_cfg_int(...) (-1)
#define adf_get_coalesc_timer(...) ((void)0)
#define ADF_COALESCING_MIN_TIME 1
#define WRITE_CSR_RING_CONFIG(...) ((void)0)
#define WRITE_CSR_RING_BASE(...) ((void)0)
#define WRITE_CSR_INT_FLAG(...) ((void)0)
#define WRITE_CSR_INT_SRCSEL(...) ((void)0)
#define ADF_RINGS_PER_INT_SRCSEL 4
#define adf_cleanup_ring(...) assert(0)
#define EXPORT_SYMBOL_GPL(...)
#define for_each_set_bit(i,ptr,n) for ((i)=0;(i)<(n);(i)++) if ((*(ptr)) & (1UL<<(i)))

/* TRANSPORT */

int main(void)
{
	struct adf_hw_device_data hw = {.get_etr_bar_id=bar_id};
	struct adf_accel_dev dev = {.hw_device=&hw};
	int cases = 0;
	resetting = 1;
	assert(!adf_init_etr_data(&dev) && !attempts && !dev.transport);
	resetting = 0;
	for (banks=1; banks<=16; banks*=2) {
		for (unsigned tx=1; tx<=8; tx*=2) {
			hw.num_rings_per_bank = 2 * tx;
			hw.tx_rings_mask = (1u << tx) - 1;
			hw.tx_rx_gap = tx;
			int count = 3 + banks * (2 + tx);
			for (fail_at=0; fail_at<=count; ++fail_at) {
				attempts = 0;
				int result = adf_init_etr_data(&dev);
				if (!fail_at) {
					assert(result == 0 && dev.transport && attempts == count);
					adf_cleanup_etr_data(&dev);
				} else {
					assert(result < 0 && attempts == fail_at);
				}
				assert(!dev.transport && !live && !published && !debug_entries);
				adf_cleanup_etr_data(&dev);
				++cases;
			}
		}
	}
	printf("Transport lifecycle passed %d cases and reset bypass\n",cases);
	return 0;
}
