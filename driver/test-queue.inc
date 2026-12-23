/* SPDX-License-Identifier: BSD-3-Clause */
#include <assert.h>
#include <stdlib.h>
#undef QAT_LOG
#define QAT_LOG(...) ((void)0)

static struct rte_mem_resource bar;
static struct rte_pci_driver driver;
static struct rte_pci_device pci;
static struct rte_mempool pool;
static struct rte_memzone zone[2];
static uint8_t ring[2][16384], cookies[128][64];
static unsigned owned, borrowed, allocated, taken, current, attempt;
static int stop, callback;
struct qat_device_info qat_pci_devs[1];
struct qat_dev_hw_spec_funcs *qat_dev_hw_spec[QAT_N_GENS];

static const struct rte_mem_resource *get_bar(struct rte_pci_device *p)
{
	assert(p == &pci);
	return stop == -8 ? NULL : &bar;
}

static void *allocate(size_t bytes)
{
	if ((int)++attempt == -stop)
		return NULL;
	allocated++;
	return calloc(1, bytes);
}
static void drop(void *p)
{
	assert(p && allocated);
	allocated--;
	free(p);
}
static const struct rte_memzone *lookup(void)
{
	assert(current < 2);
	return borrowed & (1u << current) ? &zone[current++] : NULL;
}
static const struct rte_memzone *reserve(void)
{
	unsigned i = current++;
	if (stop == -3 - (int)i)
		return NULL;
	owned |= 1u << i;
	return &zone[i];
}
static int release(const struct rte_memzone *z)
{
	unsigned mask = z == &zone[1] ? 2 : 1;
	assert((owned & mask) && !(borrowed & mask));
	owned &= ~mask;
	return 0;
}
static struct rte_mempool *make_pool(void)
{
	if (stop == -5)
		return NULL;
	owned |= 4;
	return &pool;
}
static void free_pool(struct rte_mempool *p)
{
	assert(p == &pool && (owned & 4) && !(borrowed & 4) && !taken);
	owned &= ~4u;
}
static int get_cookie(void **p)
{
	if (stop == (int)taken)
		return -ENOENT;
	assert(taken < RTE_DIM(cookies));
	*p = cookies[taken++];
	return 0;
}
static void put_cookie(void *p)
{
	assert(taken && p == cookies[taken - 1]);
	taken--;
}
#define rte_zmalloc_socket(n,bytes,a,s) allocate(bytes)
#define rte_free drop
#define rte_memzone_lookup(n) lookup()
#define rte_memzone_reserve_aligned(...) reserve()
#define rte_memzone_free release
#define rte_mempool_lookup(n) ((borrowed & 4) ? &pool : NULL)
#define rte_mempool_create(...) make_pool()
#define rte_mempool_free free_pool
#define rte_mempool_get(pool,p) get_cookie(p)
#define rte_mempool_put(pool,p) put_cookie(p)

static int qat_qp_csr_setup(struct qat_pci_device *dev, void *io, struct qat_qp *qp)
{
	assert(taken == 128 && current == 2);
	callback++;
	return stop == -6 ? -ENOTSUP : 0;
}

/* SETUP */

int main(void)
{
	struct qat_pci_device dev = {.qat_dev_gen=QAT_GEN2};
	struct qat_dev_hw_spec_funcs ops = {.qat_dev_get_transport_bar=get_bar};
	struct qat_qp_hw_data hw = {.tx_msg_size=128, .rx_msg_size=32, .rx_ring_num=1};
	struct qat_qp_config config = {.hw=&hw, .nb_descriptors=128,
			.cookie_size=64, .service_str="sym"};
	unsigned tests = 0;
	qat_pci_devs[0].pci_dev = &pci;
	driver.driver.name = "test";
	pci.driver = &driver;
	bar.addr = &bar;
	qat_dev_hw_spec[QAT_GEN2] = &ops;
	for (borrowed = 0; borrowed < 8; ++borrowed) {
		for (stop = -10; stop <= 128; ++stop) {
			struct qat_qp *qp = NULL;
			if ((stop == -3 && (borrowed & 1)) ||
			    (stop == -4 && (borrowed & 2)) ||
			    (stop == -5 && (borrowed & 4)) ||
			    (stop == -7 && !(borrowed & 4)))
				continue;
			current = attempt = callback = 0;
			pool.elt_size = stop == -7 ? 32 : 64;
			for (unsigned j=0; j<2; ++j) {
				zone[j].addr = ring[j];
				zone[j].len = sizeof(ring[j]);
				zone[j].iova = 32768 + (stop == -9 - (int)j);
			}
			int rc = qat_qp_setup(&dev, &qp, 0, &config);
			if (stop == 128) {
				assert(!rc && callback == 1 && qp && taken == 128);
				assert((owned | borrowed) == 7 && !(owned & borrowed));
				while (taken)
					put_cookie(qp->op_cookies[taken-1]);
				drop(qp->op_cookies);
				drop(qp);
				owned = 0;
			} else {
				assert(rc < 0 && !qp && !owned && !taken);
				assert(callback == (stop == -6));
				if (stop == -6)
					assert(rc == -ENOTSUP);
			}
			assert(!allocated);
			tests++;
		}
	}
	printf("QP setup passed %u RAM-only lifecycle cases\n", tests);
	return 0;
}
