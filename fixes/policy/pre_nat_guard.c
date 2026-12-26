/* SPDX-License-Identifier: Apache-2.0 */
/* Protect the original IPv4 source independently of an ABF attachment. */
#include <vnet/vnet.h>
#include <vnet/ip/ip.h>
#include <vnet/feature/feature.h>

static ip4_address_t *blocked;

static uword
guard_fn (vlib_main_t *vm, vlib_node_runtime_t *node, vlib_frame_t *frame)
{
  u32 *from = vlib_frame_vector_args (frame);
  u16 next[VLIB_FRAME_SIZE];
  vlib_buffer_t *bufs[VLIB_FRAME_SIZE];
  vlib_get_buffers (vm, from, bufs, frame->n_vectors);
  for (u32 i = 0; i < frame->n_vectors; i++)
    {
      vlib_buffer_t *b = bufs[i];
      u32 tx = vnet_buffer (b)->sw_if_index[VLIB_TX];
      u32 off = vnet_buffer (b)->ip.save_rewrite_length;
      if (tx < vec_len (blocked) && blocked[tx].as_u32 &&
          off + sizeof (ip4_header_t) <= b->current_length)
        {
          ip4_header_t *ip = vlib_buffer_get_current (b) + off;
          if ((ip->ip_version_and_header_length >> 4) == 4 &&
              ip->src_address.as_u32 != blocked[tx].as_u32)
            {
              vnet_feature_next_u16 (&next[i], b);
              continue;
            }
        }
      b->error = node->errors[0];
      next[i] = 0;
    }
  vlib_buffer_enqueue_to_next (vm, node, from, next, frame->n_vectors);
  return frame->n_vectors;
}

static char *guard_errors[] = { "protected source denied before translation" };
VLIB_REGISTER_NODE (guard_node, static) = {
  .name = "nat44-source-guard",
  .function = guard_fn,
  .vector_size = sizeof (u32),
  .type = VLIB_NODE_TYPE_INTERNAL,
  .n_errors = ARRAY_LEN (guard_errors),
  .error_strings = guard_errors,
  .n_next_nodes = 1,
  .next_nodes = { [0] = "error-drop" },
};

VNET_FEATURE_INIT (guard_feature, static) = {
  .arc_name = "ip4-output",
  .node_name = "nat44-source-guard",
  .runs_before = VNET_FEATURES ("ip4-sv-reassembly-output-feature",
    "nat-pre-in2out-output", "nat44-in2out-output-worker-handoff",
    "nat44-ed-in2out-output", "acl-plugin-out-ip4-fa"),
};

static int
guard_update (u32 index, ip4_address_t address)
{
  vec_validate (blocked, index);
  if (!!address.as_u32 != !!blocked[index].as_u32)
    {
      int rv = vnet_feature_enable_disable ("ip4-output", "nat44-source-guard",
                                             index, !!address.as_u32, 0, 0);
      if (rv)
        return rv;
    }
  blocked[index] = address;
  return 0;
}

static clib_error_t *
guard_sw_change (vnet_main_t *vnm, u32 index, u32 is_add)
{
  if (!is_add && index < vec_len (blocked) && blocked[index].as_u32 &&
      guard_update (index, (ip4_address_t){ 0 }))
    return clib_error_return (0, "cannot detach NAT44 source guard");
  return 0;
}
VNET_SW_INTERFACE_ADD_DEL_FUNCTION (guard_sw_change);

static clib_error_t *
guard_cmd (vlib_main_t *vm, unformat_input_t *input, vlib_cli_command_t *cmd)
{
  u32 index;
  ip4_address_t address = { 0 };
  if (!unformat (input, "%U", unformat_vnet_sw_interface, vnet_get_main (), &index))
    return clib_error_return (0, "expected an outside interface");
  if (!unformat (input, "clear") &&
      (!unformat (input, "%U", unformat_ip4_address, &address) ||
       !address.as_u8[0] || address.as_u8[0] >= 224 || address.as_u8[0] == 127))
    return clib_error_return (0, "expected one IPv4 unicast host or clear");
  if (unformat_check_input (input) != UNFORMAT_END_OF_INPUT ||
      guard_update (index, address))
    return clib_error_return (0, "NAT44 source guard change failed");
  vlib_cli_output (vm, "guard applied");
  return 0;
}

VLIB_CLI_COMMAND (guard_cli, static) = {
  .path = "set nat44 source-guard",
  .short_help = "set nat44 source-guard <outside-interface> <ipv4-address|clear>",
  .function = guard_cmd,
};

static clib_error_t *
guard_show_fn (vlib_main_t *vm, unformat_input_t *input, vlib_cli_command_t *cmd)
{
  for (u32 i = 0; i < vec_len (blocked); i++)
    if (blocked[i].as_u32)
      vlib_cli_output (vm, "%U block %U", format_vnet_sw_if_index_name,
                       vnet_get_main (), i, format_ip4_address, &blocked[i]);
  return 0;
}

VLIB_CLI_COMMAND (guard_show, static) = {
  .path = "show nat44 source-guard",
  .short_help = "show nat44 source-guard",
  .function = guard_show_fn,
};
