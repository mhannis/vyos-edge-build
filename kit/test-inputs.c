/* SPDX-License-Identifier: Apache-2.0
 * Unit fixture. The implementation included below comes from the actual
 * patched source, with small stand-ins for the VPP pool, vectors and update. */
#include <assert.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
typedef uint32_t u32;
typedef uintptr_t uword;
typedef struct { u32 id, protocol, inbound; struct { u32 t_src,t_dst; } tunnel; } ipsec_sa_t;
typedef struct { u32 reqid, tun_sw_if_idx; struct { int expired; } sync; } sa_life_limits_t;
typedef struct { u32 itp_out_sa, itp_n_sa_in, itp_in_sas[4]; } ipsec_tun_protect_t;
typedef struct { unsigned sa_pool; } ipsec_main_t;
static ipsec_main_t ipsec_main;
static ipsec_sa_t pool[12];
static sa_life_limits_t life[12];
static uword entries[12];
static ipsec_tun_protect_t protection;
static int active, updates;
#define ITP_MAX_N_SA_IN 4
#define VNET_API_ERROR_LIMIT_EXCEEDED -2
#define VNET_API_ERROR_INVALID_VALUE -1
#define ipsec_sa_get(i) (&pool[i])
#define ipsec_sa_is_set_IS_INBOUND(sa) ((sa)->inbound)
#define ip_address_cmp(a,b) (*(a) != *(b))
#define hash_get(h,id) (entries[id] ? &entries[id] : NULL)
#define pool_foreach_index(i,n) for ((i)=0;(i)<(n);++(i))
#define vec_len(p) ((p) ? (p)[-1] : 0u)
#define vec_free(p) do { if (p) free((p)-1); } while (0)
#define vec_add1(p,v) do { if(!(p)) (p)=(u32 *)calloc(5,sizeof(u32))+1; (p)[(p)[-1]++]=(v); } while(0)
static ipsec_tun_protect_t *lcp_xfrm_protection(u32 i) {
  assert(i==7);
  return active ? &protection : NULL;
}
static int ipsec_tun_protect_update(u32 i,void *nh,u32 out,u32 *in) {
  assert(i==7 && nh==NULL);
  active=1;
  updates++;
  protection.itp_out_sa=out;
  protection.itp_n_sa_in=vec_len(in);
  if(in) memcpy(protection.itp_in_sas,in,vec_len(in)*sizeof(u32));
  vec_free(in);
  return 0;
}
#include "bind-inputs.inc"
int main(void) {
  pool[0]=(ipsec_sa_t){0,1,0,{10,20}};
  for(u32 i=1;i<12;i++) {
    pool[i]=(ipsec_sa_t){i,1,1,{20,10}};
    life[i]=(sa_life_limits_t){42,7,{0}};
    entries[i]=(uword)&life[i];
  }
  life[3].reqid=43;
  life[4].tun_sw_if_idx=8;
  life[5].sync.expired=1;
  pool[6].tunnel.t_src=21;
  pool[7].protocol=2;
  entries[8]=0;
  ipsec_main.sa_pool=1;
  assert(!lcp_xfrm_bind_inputs(7,pool,42,NULL) && !active);
  ipsec_main.sa_pool=9;
  assert(!lcp_xfrm_bind_inputs(7,pool,42,NULL));
  assert(protection.itp_n_sa_in==2 && protection.itp_in_sas[0]==1 && protection.itp_in_sas[1]==2);
  assert(!lcp_xfrm_bind_inputs(7,pool,42,NULL) && updates==1);
  /* Recreate R5's incomplete pair and retire its only attached input. */
  protection.itp_n_sa_in=1;
  u32 retiring=1;
  assert(!lcp_xfrm_bind_inputs(7,pool,42,&retiring));
  assert(protection.itp_n_sa_in==1 && protection.itp_in_sas[0]==2);
  entries[1]=0;
  protection.itp_n_sa_in=0;
  assert(!lcp_xfrm_bind_inputs(7,pool,42,NULL) && protection.itp_in_sas[0]==2 && protection.itp_n_sa_in==1);
  ipsec_main.sa_pool=12;
  assert(!lcp_xfrm_bind_inputs(7,pool,42,NULL) && protection.itp_n_sa_in==4);
  entries[1]=(uword)&life[1];
  assert(lcp_xfrm_bind_inputs(7,pool,42,NULL)==VNET_API_ERROR_LIMIT_EXCEEDED && protection.itp_n_sa_in==4);
  entries[1]=0;
  ipsec_main.sa_pool=9;
  retiring=2;
  assert(!lcp_xfrm_bind_inputs(7,pool,42,&retiring) && !protection.itp_n_sa_in);
  return 0;
}
