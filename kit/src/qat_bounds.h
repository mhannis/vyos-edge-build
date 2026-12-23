/* SPDX-License-Identifier: Apache-2.0 */
#ifndef EDGE_QAT_BOUNDS_H
#define EDGE_QAT_BOUNDS_H
#include <stdint.h>

/* All checks precede address arithmetic. Intervals are half open. */
static inline int
edge_span (uintptr_t base, uintptr_t size, uintptr_t pos, uintptr_t len)
{
  return len && pos >= base && size <= UINTPTR_MAX - base &&
         pos - base <= size && len <= size - (pos - base);
}

/* Same buffer layout as vlib_buffer_pool_create in pinned VPP 25.10. */
static inline int
edge_slot (uintptr_t start, uintptr_t size, uintptr_t stride, unsigned page_shift,
           uintptr_t slot)
{
  return stride && page_shift < 8 * sizeof (uintptr_t) && slot > start &&
         edge_span (start, size, slot, stride) && slot + stride < start + size &&
         slot % stride == 0 && (slot >> page_shift) == ((slot + stride) >> page_shift);
}

/* Dedicated single-buffer ESP GCM profile. IV and AAD use VPP scratch
 * headroom. Require the whole authentication tag after the payload. */
static inline int
edge_layout (uintptr_t lo, uintptr_t size, uintptr_t payload, uint32_t len,
             uintptr_t iv, uintptr_t aad, unsigned aad_size, uintptr_t tag)
{
  return (aad_size == 8 || aad_size == 12) &&
         edge_span (lo, size, payload, len) &&
         edge_span (lo, size, aad, aad_size) && edge_span (lo, size, iv, 12) &&
         edge_span (lo, size, tag, 16) && aad + aad_size <= iv &&
         iv + 12 <= payload && tag == payload + len;
}
#endif
