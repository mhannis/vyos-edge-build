/* SPDX-License-Identifier: Apache-2.0 */
#include <assert.h>
#include <stdio.h>
typedef unsigned u32;
typedef struct { int name, handle, queue, uncertain; } edge_rx_t;
typedef struct { int name, port_id, flags; } dpdk_device_t;
struct rte_flow_error { int code; };
static edge_rx_t edge_rules[] = {{.name=1}, {.name=1}, {.name=2}};
#define DPDK_DEVICE_FLAG_ADMIN_UP 1
#define vec_len(v) (sizeof(v) / sizeof((v)[0]))
#define vec_is_equal(a,b) ((a)==(b))
#define vec_foreach(r,v) for ((r)=(v); (r)<(v)+vec_len(v); ++(r))
#define dpdk_log_warn(...) ((void)0)
static int mac=1, active[3], reject, fail, creates, destroys;
static int rte_flow_destroy (int port, int h, struct rte_flow_error *err)
{
  assert (edge_rules[h-1].name == port && active[h-1]);
  ++destroys;
  if (fail == h) return -1;
  active[h-1]=0;
  return 0;
}
static int edge_rx_add (dpdk_device_t *xd, edge_rx_t *r)
{
  int i = r-edge_rules;
  assert (!active[i] && xd->name == r->name);
  if (reject == i+1) return -1;
  r->handle=i+1;
  active[i]=mac;
  ++creates;
  return 0;
}
static void
#include "lifecycle.inc"

static void stop (dpdk_device_t *xd, int rc)
{
  edge_rx_stop (xd);
  if (!rc) active[0]=active[1]=0; /* mlx5 port flush */
  edge_rx_stopped (xd,rc);
}
int main (void)
{
  dpdk_device_t p={1,1,1}, other={2,2,1};
  edge_rx_start (&other);
  edge_rx_start (&p);
  edge_rx_start (&p);
  assert (creates==3 && !destroys);
  fail=1;
  stop (&p,0);
  edge_rx_start (&p);
  assert (creates==5 && active[0] && active[1]);
  fail=0;
  mac=2;
  edge_rx_mac_changed (&p);
  assert (active[0]==2 && active[1]==2 && active[2]==1);
  fail=1;
  mac=3;
  edge_rx_mac_changed (&p);
  assert (edge_rules[0].uncertain && !edge_rules[0].handle && !active[1]);
  int old=destroys;
  stop (&p,-1);
  edge_rx_start (&p);
  assert (destroys==old && edge_rules[1].uncertain && !active[1]);
  fail=0;
  stop (&p,0);
  p.flags=0;
  edge_rx_mac_changed (&p);
  assert (!active[0] && !active[1]);
  p.flags=1;
  reject=2;
  edge_rx_start (&p);
  assert (!active[0] && !active[1]);
  reject=0;
  edge_rx_start (&p);
  assert (active[0]==3 && active[1]==3 && active[2]==1);
  puts ("Port restart, MAC refresh, ambiguous cleanup, rollback and port isolation passed");
}
