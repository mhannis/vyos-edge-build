/* SPDX-License-Identifier: Apache-2.0
 * Guard the pinned VPP DPDK cryptodev driver's async enqueue boundary.
 * Never retry a submitted frame, inspect keys or change ESP parameters.
 */
#include <vlib/vlib.h>
#include <vnet/crypto/crypto.h>
#include "qat_bounds.h"

#define GCM_OP(a, d) VNET_CRYPTO_OP_AES_256_GCM_TAG16_AAD##a##_##d
static const u8 aad_bytes[VNET_CRYPTO_N_OP_IDS] = {
  [GCM_OP(8, ENC)] = 8, [GCM_OP(8, DEC)] = 8,
  [GCM_OP(12, ENC)] = 12, [GCM_OP(12, DEC)] = 12
};
static vnet_crypto_frame_enq_fn_t *driver[VNET_CRYPTO_N_OP_IDS];
static int installed;
enum { OK, FRAME, SLOT, CHAIN, RANGE, MAPPING, DRIVER, N_STATS };
static const char *labels[] = { "accepted-packets", "frame", "slot",
                                "chain", "range", "mapping", "driver" };
typedef struct {
  CLIB_CACHE_LINE_ALIGN_MARK (cacheline0);
  u64 n[N_STATS];
} guard_stats_t;
static guard_stats_t *stats;

static_always_inline int
check_buffer (vlib_main_t *vm, u32 bi, vnet_crypto_async_frame_elt_t *e, u8 aad)
{
  vlib_buffer_main_t *bm = vm->buffer_main;
  uword offset = (uword) bi << CLIB_LOG2_CACHE_LINE_BYTES;
  vlib_buffer_pool_t *bp;
  if (!bi || offset >= bm->buffer_mem_size)
    return SLOT;
  uword addr = bm->buffer_mem_start + offset;
  vec_foreach (bp, bm->buffer_pools)
    {
      uword slot = addr - bm->ext_hdr_size;
      if (!edge_slot (bp->start, bp->size, bp->alloc_size, bp->log2_page_size, slot))
        continue;
      vlib_buffer_t *b = (vlib_buffer_t *) addr;
      if (b->buffer_pool_index != bp->index || !b->ref_count)
        return SLOT;
      if ((e->flags & VNET_CRYPTO_OP_FLAG_CHAINED_BUFFERS) ||
          (b->flags & VLIB_BUFFER_NEXT_PRESENT))
        return CHAIN;
      uword data = pointer_to_uword (b->data);
      uword lo = data - VLIB_BUFFER_PRE_DATA_SIZE;
      uword size = bp->data_size + VLIB_BUFFER_PRE_DATA_SIZE;
      uword payload = data + e->crypto_start_offset;
      if (!edge_layout (lo, size, payload, e->crypto_total_length,
                        pointer_to_uword (e->iv), pointer_to_uword (e->aad),
                        aad, pointer_to_uword (e->tag)))
        return RANGE;
      /* These addresses must translate consistently within one pool page.
       * This is a sanity check on VPP's translation, not DMA isolation. */
      uword phys = vlib_buffer_get_pa (vm, b);
      if (phys <= VLIB_BUFFER_PRE_DATA_SIZE || phys > UINTPTR_MAX - bp->data_size ||
          vlib_physmem_get_pa (vm, e->iv) != phys + (pointer_to_uword (e->iv) - data) ||
          vlib_physmem_get_pa (vm, e->tag) != phys + (pointer_to_uword (e->tag) - data))
        return MAPPING;
      return OK;
    }
  return SLOT;
}

static int
guard_enqueue (vlib_main_t *vm, vnet_crypto_async_frame_t *f)
{
  guard_stats_t *s = &stats[vm->thread_index];
  int why = FRAME;
  unsigned op = f->op;
  if (op >= VNET_CRYPTO_N_OP_IDS || !driver[op] || !f->n_elts ||
      f->n_elts > VNET_CRYPTO_FRAME_SIZE)
    goto reject;
  for (unsigned i = 0; i < f->n_elts; i++)
    {
      why = check_buffer (vm, f->buffer_indices[i], f->elts + i, aad_bytes[op]);
      if (PREDICT_FALSE (why != OK))
        goto reject;
    }
  u16 count = f->n_elts;
  int rc = driver[op] (vm, f);
  if (rc == 0)
    s->n[OK] += count;
  else
    s->n[DRIVER]++;
  return rc;
reject:
  s->n[why]++;
  /* ESP already owns the failed-submit drop and recycle path. */
  return -1;
}

/* Non-MP-safe CLI runs under the VPP worker barrier. Executed before
 * enabling async IPsec. Preflight all four handlers before changing any. */
static clib_error_t *
guard_cli (vlib_main_t *vm, unformat_input_t *input, vlib_cli_command_t *cmd)
{
  vnet_crypto_main_t *cm = &crypto_main;
  uword *idx = hash_get_mem (cm->engine_index_by_name, "dpdk_cryptodev");
  int enable = cmd->function_arg != 0;
  unsigned t = VNET_CRYPTO_HANDLER_TYPE_ASYNC;
  int ready = idx && *idx < vec_len (cm->engines);
  for (unsigned i = 0; ready && i < VNET_CRYPTO_N_OP_IDS; ++i)
    if (aad_bytes[i])
      {
        void *fn = cm->engines[*idx].ops[i].handlers[t];
        ready = fn && cm->opt_data[i].active_engine_index[t] == *idx &&
                cm->opt_data[i].handlers[t] == fn &&
                (installed ? fn == guard_enqueue : fn != guard_enqueue);
      }
  if (enable && !ready)
    return clib_error_return (0, "DPDK GCM handlers unavailable");
  if (enable && !installed)
    {
      vec_validate_aligned (stats, vlib_get_n_threads () - 1, CLIB_CACHE_LINE_BYTES);
      for (unsigned i = 0; i < VNET_CRYPTO_N_OP_IDS; ++i)
        if (aad_bytes[i])
          {
            driver[i] = cm->engines[*idx].ops[i].handlers[t];
            vnet_crypto_register_enqueue_handler (vm, *idx, i, guard_enqueue);
          }
      installed = 1;
    }
  vlib_cli_output (vm, "guard-active %u", installed && ready);
  for (int j = 0; j < N_STATS; ++j)
    {
      u64 total = 0;
      for (unsigned i = 0; i < vec_len (stats); ++i)
        total += stats[i].n[j];
      vlib_cli_output (vm, "%s %llu", labels[j], total);
    }
  return 0;
}
VLIB_CLI_COMMAND (edge_guard_enable, static) = {
  .path = "edge qat guard enable", .short_help = "edge qat guard enable",
  .function = guard_cli, .function_arg = 1,
};
VLIB_CLI_COMMAND (edge_guard_show, static) = {
  .path = "show edge qat guard", .short_help = "show edge qat guard",
  .function = guard_cli,
};
