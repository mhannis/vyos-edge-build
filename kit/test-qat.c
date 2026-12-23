/* SPDX-License-Identifier: Apache-2.0 */
#include <assert.h>
#include "src/qat_bounds.h"
int main (void)
{
  assert (edge_slot (0, 8192, 256, 12, 256));
  assert (!edge_slot (0, 8192, 256, 12, 257));
  assert (!edge_slot (0, 8192, 256, 12, 3840));
  assert (!edge_slot (0, 8192, 0, 12, 256));
  assert (!edge_slot (0, 8192, 256, 64, 256));
  assert (!edge_span (UINTPTR_MAX - 8, 10, UINTPTR_MAX - 7, 1));
  assert (!edge_span (64, 128, 63, 1));
  assert (!edge_span (64, 128, 65, UINTPTR_MAX));
  assert (edge_layout (128, 256, 192, 176, 144, 132, 12, 368));
  assert (edge_layout (128, 256, 192, 176, 144, 132, 8, 368));
  assert (!edge_layout (128, 256, 192, 177, 144, 132, 8, 369));
  assert (!edge_layout (128, 256, 192, 176, 144, 132, 8, 367));
  assert (!edge_layout (128, 256, 192, 0, 144, 132, 8, 192));
  assert (!edge_layout (128, 256, 192, 176, 144, 0, 8, 368));
  assert (!edge_layout (128, 256, 192, 176, 184, 132, 8, 368));
  assert (!edge_layout (128, 256, 192, 176, 144, 140, 8, 368));
  assert (!edge_layout (128, 256, 192, 176, 144, 132, 16, 368));
  return 0;
}
