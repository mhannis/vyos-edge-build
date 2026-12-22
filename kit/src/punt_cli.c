/* SPDX-License-Identifier: Apache-2.0 */
/* Keep the underlying VPP counters intact. The tunnel input node aggregates
 * zero-SPI UDP punts with non-matching ESP. Use the independent reasons. */
#include <vlib/vlib.h>
#include <vlib/punt.h>
#include <vnet/ipsec/ipsec_punt.h>

static clib_error_t *
edge_punts (vlib_main_t *vm, unformat_input_t *input, vlib_cli_command_t *cmd)
{
  vlib_counter_t c;
  const char *names[] = {
    [IPSEC_PUNT_IP4_SPI_UDP_0] = "udp-zero-spi4",
    [IPSEC_PUNT_IP6_SPI_UDP_0] = "udp-zero-spi6",
    [IPSEC_PUNT_IP4_NO_SUCH_TUNNEL] = "unknown-tunnel4",
    [IPSEC_PUNT_IP6_NO_SUCH_TUNNEL] = "unknown-tunnel6",
  };
  for (u32 i = 0; i < IPSEC_PUNT_N_REASONS; ++i)
    {
      u32 index = ipsec_punt_reason[i];
      if (index >= vlib_combined_counter_n_counters (&punt_counters))
        return clib_error_return (0, "IPsec punt reason unavailable");
      vlib_get_combined_counter (&punt_counters, index, &c);
      vlib_cli_output (vm, "%s %llu", names[i], (unsigned long long) c.packets);
    }
  return 0;
}

VLIB_CLI_COMMAND (edge_punts_cmd, static) = {
  .path = "show edge ipsec punts",
  .short_help = "show edge ipsec punts",
  .function = edge_punts,
};
