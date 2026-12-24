/* SPDX-License-Identifier: Apache-2.0
 * Opt-in mlx5 RX placement. No mark, drop, RSS changes or graph bypass.
 * Called on the port control path, never per packet. */
#include <rte_flow.h>
typedef struct {
  u8 *name;
  ip4_address_t peer, local;
  u32 prefix, queue;
  u8 nat_t;
  struct rte_flow *handle;
} edge_rx_t;
static edge_rx_t *edge_rules;

static u32
edge_mask (u32 n)
{
  return clib_host_to_net_u32 (~0u << (32 - n));
}

static clib_error_t *
edge_rx_parse (vlib_main_t *vm, unformat_input_t *in)
{
  while (unformat_check_input (in) != UNFORMAT_END_OF_INPUT)
    {
      edge_rx_t r = {0}, *other;
      if (unformat (in, "nat-t %v %U %U queue %u", &r.name,
                    unformat_ip4_address, &r.peer, unformat_ip4_address,
                    &r.local, &r.queue))
        r.nat_t = 1, r.prefix = 32;
      else if (!unformat (in, "dst %v %U/%u queue %u", &r.name,
                          unformat_ip4_address, &r.local, &r.prefix, &r.queue))
        return clib_error_return (0, "invalid edge RX rule");
      if (!r.prefix || r.prefix > 32 || r.queue > 65535 ||
          (r.local.as_u32 & ~edge_mask (r.prefix)) ||
          (r.nat_t && !r.peer.as_u32))
        return clib_error_return (0, "invalid edge RX prefix or queue");
      vec_foreach (other, edge_rules)
        {
          if (!vec_is_equal (other->name, r.name))
            continue;
          u32 mask = edge_mask (clib_min (other->prefix, r.prefix));
          if (((r.local.as_u32 ^ other->local.as_u32) & mask) == 0 &&
              (!r.nat_t || !other->nat_t || r.peer.as_u32 == other->peer.as_u32))
            return clib_error_return (0, "overlapping edge RX rules");
        }
      vec_add1 (edge_rules, r);
    }
  return 0;
}
VLIB_CONFIG_FUNCTION (edge_rx_parse, "edge-rx");

static int
edge_rx_add (dpdk_device_t *xd, edge_rx_t *r)
{
  struct rte_flow_attr attr = { .ingress = 1 };
  struct rte_flow_item_eth eth = {0}, em = {0};
  struct rte_flow_item_ipv4 ip = {0}, im = {0};
  struct rte_flow_item_udp udp = {0}, um = {0};
  struct rte_flow_item items[4] = {
    { .type = RTE_FLOW_ITEM_TYPE_ETH, .spec = &eth, .mask = &em },
    { .type = RTE_FLOW_ITEM_TYPE_IPV4, .spec = &ip, .mask = &im },
    { .type = RTE_FLOW_ITEM_TYPE_END }, { .type = RTE_FLOW_ITEM_TYPE_END }
  };
  struct rte_flow_action_queue queue = { .index = r->queue };
  struct rte_flow_action actions[] = {
    { .type = RTE_FLOW_ACTION_TYPE_QUEUE, .conf = &queue },
    { .type = RTE_FLOW_ACTION_TYPE_END }
  };
  struct rte_flow_error error = {0};
  struct rte_eth_dev_info info;
  if (r->queue >= xd->conf.n_rx_queues ||
      rte_eth_dev_info_get (xd->port_id, &info) || !info.driver_name ||
      (strcmp (info.driver_name, "mlx5_pci") && strcmp (info.driver_name, "net_mlx5")) ||
      rte_eth_macaddr_get (xd->port_id, &eth.hdr.dst_addr))
    return -1;
  clib_memset (&em.hdr.dst_addr, 0xff, sizeof (em.hdr.dst_addr));
  ip.hdr.dst_addr = r->local.as_u32;
  im.hdr.dst_addr = edge_mask (r->prefix);
  if (r->nat_t)
    {
      ip.hdr.src_addr = r->peer.as_u32;
      im.hdr.src_addr = ~0u;
      udp.hdr.dst_port = clib_host_to_net_u16 (4500);
      um.hdr.dst_port = 0xffff;
      items[2] = (struct rte_flow_item) {
        .type = RTE_FLOW_ITEM_TYPE_UDP, .spec = &udp, .mask = &um
      };
    }
  if (!rte_flow_validate (xd->port_id, &attr, items, actions, &error))
    r->handle = rte_flow_create (xd->port_id, &attr, items, actions, &error);
  if (r->handle)
    return 0;
  dpdk_log_warn ("RX steering rejected on port %u queue %u type %d: %s",
                 xd->port_id, r->queue, (int) error.type,
                 error.message ? error.message : "no reason");
  return -1;
}

static void
edge_rx_stop (dpdk_device_t *xd)
{
  for (u32 n = vec_len (edge_rules); n > 0; n--)
    {
      edge_rx_t *r = &edge_rules[n - 1];
      if (!r->handle || !vec_is_equal (xd->name, r->name))
        continue;
      struct rte_flow_error err = {0};
      if (rte_flow_destroy (xd->port_id, r->handle, &err))
        dpdk_log_warn ("RX steering destroy failed on port %u", xd->port_id);
      else
        r->handle = 0;
    }
}

static void
edge_rx_start (dpdk_device_t *xd)
{
  edge_rx_t *r;
  vec_foreach (r, edge_rules)
    if (vec_is_equal (xd->name, r->name) && !r->handle && edge_rx_add (xd, r))
      {
        dpdk_log_warn ("RX steering unavailable on port %u", xd->port_id);
        edge_rx_stop (xd);
        break;
      }
}

static clib_error_t *
edge_rx_show (vlib_main_t *vm, unformat_input_t *input, vlib_cli_command_t *cmd)
{
  edge_rx_t *r;
  vec_foreach (r, edge_rules)
    vlib_cli_output (vm, "%v %s queue %u %s", r->name,
                     r->nat_t ? "nat-t" : "dst", r->queue,
                     r->handle ? "installed" : "inactive");
  return 0;
}
VLIB_CLI_COMMAND (edge_rx_show_cmd, static) = {
  .path = "show edge rx steering", .short_help = "show edge rx steering",
  .function = edge_rx_show,
};
