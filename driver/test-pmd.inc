/* SPDX-License-Identifier: BSD-3-Clause */
#include <assert.h>
static uint8_t packet[1600];
static uint8_t aad_slot[16];
static struct qat_sym_session session;
static struct rte_memseg maps[2];
struct rte_memseg *rte_mem_virt2memseg(const void *va, const struct rte_memseg_list *list)
{
	(void)list;
	for (unsigned i = 0; i < 2; i++)
		if (maps[i].addr == va)
			return &maps[i];
	return NULL;
}
int edge_packet_dma(const void *p, uint64_t iova, size_t n)
{
	uintptr_t offset = (uintptr_t)p - (uintptr_t)packet;
	return offset < sizeof(packet) && n <= sizeof(packet) - offset &&
		iova == 4096 + offset;
}
int main(void)
{
	uint8_t queue[1024] __attribute__((aligned(128))) = {0};
	void *cookies[8] = {0};
	struct qat_pci_device vf = {.qat_dev_id=1};
	struct qat_qp qp = {.qat_dev=&vf, .max_inflights=7, .nb_descriptors=8, .op_cookies=cookies,
		.qat_dev_gen=QAT_GEN2, .tx_q={.base_addr=queue, .modulo_mask=1023,
		.trailz=7, .msg_size=128}};
	struct qat_sym_dp_ctx dc = {.session=&session};
	struct rte_crypto_vec v = {.base=packet+32,.iova=4128,.len=1448};
	struct rte_crypto_va_iova_ptr iv = {.va=packet,.iova=4096};
	struct rte_crypto_va_iova_ptr tag = {.va=packet+1480,.iova=5576};
	struct rte_crypto_va_iova_ptr aad = {.va=aad_slot,.iova=8192};
	union rte_crypto_sym_ofs ofs = {.raw=0};
	session.qat_hash_alg=ICP_QAT_HW_AUTH_ALGO_GALOIS_128;
	session.cipher_iv.length=12;
	session.digest_length=16;
	session.aad_len=8;
	session.fw_req.cd_pars.u.s.content_desc_addr=session.cd_paddr=16384;
	session.fw_req.cd_pars.u.s.content_desc_params_sz=8;
	struct icp_qat_fw_la_auth_req_params *ap = (void *)((uint8_t *)
		&session.fw_req.serv_specif_rqpars + ICP_QAT_FW_HASH_REQUEST_PARAMETERS_OFFSET);
	ap->u2.aad_sz=16;
	maps[0].addr=aad_slot; maps[0].iova=aad.iova; maps[0].len=16;
	maps[1].addr=&session.cd; maps[1].iova=session.cd_paddr; maps[1].len=sizeof(session.cd);
#define BUILD() qat_sym_dp_enqueue_single_aead_gen1(&qp,(void *)&dc,&v,1,ofs,&iv,&tag,&aad,&dc)
#define DENIED(reason) do { assert(BUILD() < 0); assert(edge_qat_count(reason)==1); \
	assert(dc.cached_enqueue==0 && dc.tail==0 && qp.tx_q.tail==0); } while(0)
	qp.max_inflights=0; DENIED(5); qp.max_inflights=7;
	session.aad_len=0; DENIED(1); session.aad_len=8;
	tag.iova++; DENIED(2); tag.iova--;
	maps[0].len=15; DENIED(3); maps[0].len=16;
	ap->u2.aad_sz=0; DENIED(4); ap->u2.aad_sz=16;
	assert(BUILD()==0);
	session.aad_len=12;
	vf.qat_dev_id=255;
	assert(BUILD()==0);
	assert(edge_vfs[1].validated==1 && edge_vfs[255].validated==1);
	assert(dc.tail==256 && dc.cached_enqueue==2 && edge_qat_count(0)==2);
	assert(qp.tx_q.tail==0 && !qp.enqueued);
	puts("PMD RAM test passed: two accepted, five rejected, no hardware submissions");
	return 0;
}
