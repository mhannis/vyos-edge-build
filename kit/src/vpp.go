package main

import (
	"errors"
	"fmt"
	"go.fd.io/govpp/api"
	a "go.fd.io/govpp/binapi/acl"
	at "go.fd.io/govpp/binapi/acl_types"
	intf "go.fd.io/govpp/binapi/interface"
	it "go.fd.io/govpp/binapi/interface_types"
	ip "go.fd.io/govpp/binapi/ip_types"
	"net/netip"
	"regexp"
	"slices"
	"strings"
	"time"
)

const all = 0xffffffff
const batch = 800

type client struct {
	ch   api.Channel
	port it.InterfaceIndex
}
type chain struct {
	ids  []uint32
	nets []netip.Prefix
	base *a.ACLDetails
}

var unsafe = errors.New("unexpected ACL chain or rule")
var owned = regexp.MustCompile("^LBF1-[0-9a-f]{16}-[0-9]{1,2}$")

func (c *client) setup(lan string) error {
	ch := c.ch
	ch.SetReplyTimeout(10 * time.Second)
	if e := ch.CheckCompatiblity(&intf.SwInterfaceDump{}, &intf.SwInterfaceDetails{}, &a.ACLDump{}, &a.ACLDetails{}, &a.ACLInterfaceListDump{}, &a.ACLInterfaceListDetails{}, &a.ACLDel{}, &a.ACLDelReply{}, &a.ACLAddReplace{}, &a.ACLAddReplaceReply{}, &a.ACLInterfaceSetACLList{}, &a.ACLInterfaceSetACLListReply{}, &a.ACLStatsIntfCountersEnable{}, &a.ACLStatsIntfCountersEnableReply{}); e != nil {
		return e
	}
	q := ch.SendMultiRequest(&intf.SwInterfaceDump{SwIfIndex: all})
	matches := 0
	for {
		var r intf.SwInterfaceDetails
		done, e := q.ReceiveReply(&r)
		if e != nil {
			return e
		}
		if done {
			break
		}
		if r.InterfaceName == lan {
			matches++
			c.port = r.SwIfIndex
		}
	}
	if matches != 1 {
		return errors.New("LAN not ready")
	}
	return nil
}
func (c *client) get(id uint32) (*a.ACLDetails, error) {
	q := c.ch.SendMultiRequest(&a.ACLDump{ACLIndex: id})
	var r, other a.ACLDetails
	done, e := q.ReceiveReply(&r)
	if e != nil {
		return nil, e
	}
	if done || r.ACLIndex != id {
		return nil, unsafe
	}
	done, e = q.ReceiveReply(&other)
	if e != nil {
		return nil, e
	}
	if !done {
		return nil, unsafe
	}
	return &r, nil
}
func (c *client) ids() ([]uint32, error) {
	q := c.ch.SendMultiRequest(&a.ACLInterfaceListDump{SwIfIndex: c.port})
	var r, other a.ACLInterfaceListDetails
	done, e := q.ReceiveReply(&r)
	if e != nil {
		return nil, e
	}
	if done || r.SwIfIndex != c.port || len(r.Acls) > 90 || int(r.NInput) != len(r.Acls) {
		return nil, unsafe
	}
	done, e = q.ReceiveReply(&other)
	if e != nil {
		return nil, e
	}
	if !done {
		return nil, unsafe
	}
	for i, id := range r.Acls {
		if id == all || slices.Contains(r.Acls[:i], id) {
			return nil, unsafe
		}
	}
	return r.Acls, nil
}
func isBase(b *a.ACLDetails) bool {
	if b.Tag != "LABLAN" || len(b.R) < 5 {
		return false
	}
	for _, r := range b.R {
		if r.IsPermit > 1 {
			return false
		}
	}
	var v4, v6 bool
	for _, r := range b.R[len(b.R)-2:] {
		if r.Proto != 0 || r.IsPermit != 0 || r.SrcPrefix.Len != 0 || r.DstPrefix.Len != 0 || r.SrcPrefix.Address.Af != r.DstPrefix.Address.Af {
			return false
		}
		switch r.DstPrefix.Address.Af {
		case 0:
			v4 = true
		case 1:
			v6 = true
		}
	}
	return v4 && v6
}
func page(p *a.ACLDetails) ([]netip.Prefix, error) {
	if !owned.MatchString(p.Tag) || len(p.R) == 0 || len(p.R) > batch {
		return nil, unsafe
	}
	var out []netip.Prefix
	for _, r := range p.R {
		if r.IsPermit != 0 || r.Proto != 0 || r.SrcPrefix.Len != 0 || r.DstPrefix.Address.Af != r.SrcPrefix.Address.Af || r.SrcportOrIcmptypeFirst != 0 || r.SrcportOrIcmptypeLast != 65535 || r.DstportOrIcmpcodeFirst != 0 || r.DstportOrIcmpcodeLast != 65535 || r.TCPFlagsMask != 0 || r.TCPFlagsValue != 0 {
			return nil, unsafe
		}
		n, e := netip.ParsePrefix(r.DstPrefix.String())
		if e != nil || !ok(n) {
			return nil, unsafe
		}
		out = append(out, n)
	}
	return out, nil
}
func (c *client) current() (*chain, error) {
	ids, e := c.ids()
	if e != nil {
		return nil, e
	}
	if len(ids) == 0 {
		return nil, unsafe
	}
	b, e := c.get(ids[len(ids)-1])
	if e != nil {
		return nil, e
	}
	if !isBase(b) {
		return nil, unsafe
	}
	s := &chain{ids: ids, base: b}
	for j, id := range ids[:len(ids)-1] {
		p, e := c.get(id)
		if e != nil {
			return nil, e
		}
		if len(ids) == 2 && isGuard(p) {
			continue
		}
		v, e := page(p)
		if e != nil || !strings.HasSuffix(p.Tag, fmt.Sprintf("-%d", j)) {
			return nil, unsafe
		}
		s.nets = append(s.nets, v...)
	}
	return s, nil
}
func rules(nets []netip.Prefix) []at.ACLRule {
	out := make([]at.ACLRule, len(nets))
	for i, n := range nets {
		p, e := ip.ParsePrefix(n.String())
		if e != nil {
			panic("invalid parsed prefix")
		}
		out[i] = at.ACLRule{DstPrefix: p, SrcportOrIcmptypeLast: 65535, DstportOrIcmpcodeLast: 65535}
		out[i].SrcPrefix.Address.Af = p.Address.Af
	}
	return out
}
func (c *client) release(ids []uint32) error {
	// VPP also refuses deletion of an attached ACL.
	if len(ids) == 0 {
		return nil
	}
	used := map[uint32]bool{}
	q := c.ch.SendMultiRequest(&a.ACLInterfaceListDump{SwIfIndex: all})
	for {
		var d a.ACLInterfaceListDetails
		done, e := q.ReceiveReply(&d)
		if e != nil {
			return e
		}
		if done {
			break
		}
		for _, id := range d.Acls {
			used[id] = true
		}
	}
	for _, id := range ids {
		if used[id] {
			continue
		}
		p, e := c.get(id)
		if e != nil {
			return e
		}
		if _, e = page(p); e != nil && !isGuard(p) {
			return e
		}
		if e = c.ch.SendRequest(&a.ACLDel{ACLIndex: id}).ReceiveReply(&a.ACLDelReply{}); e != nil {
			return e
		}
	}
	return nil
}
func (c *client) attach(ids []uint32) error {
	return c.ch.SendRequest(&a.ACLInterfaceSetACLList{SwIfIndex: c.port, NInput: uint8(len(ids)), Acls: ids}).ReceiveReply(&a.ACLInterfaceSetACLListReply{})
}
func (c *client) apply(before *chain, l *list, persist func() error) (err error) {
	// VPP 25.10 acl.c sends VL_API_ACL_DEL_REPLY for this counter request.
	// Decode the actual retval-only reply. No delete request is sent here.
	if e := c.ch.SendRequest(&a.ACLStatsIntfCountersEnable{Enable: true}).ReceiveReply(&a.ACLDelReply{}); e != nil {
		return e
	}
	if slices.Equal(before.nets, l.nets) {
		return persist()
	}
	var created, next []uint32
	committed := false
	defer func() {
		if !committed {
			if len(next) > 0 {
				if ids, e := c.ids(); e == nil && slices.Equal(ids, next) {
					err = errors.Join(err, c.attach(before.ids))
				}
			}
			err = errors.Join(err, c.release(created))
		}
	}()
	for chunk := range slices.Chunk(l.nets, batch) {
		tag := fmt.Sprintf("LBF1-%s-%d", l.digest, len(created))
		var r a.ACLAddReplaceReply
		if e := c.ch.SendRequest(&a.ACLAddReplace{ACLIndex: all, Tag: tag, R: rules(chunk)}).ReceiveReply(&r); e != nil {
			return e
		}
		if r.ACLIndex == all || slices.Contains(before.ids, r.ACLIndex) {
			return unsafe
		}
		created = append(created, r.ACLIndex)
		p, e := c.get(r.ACLIndex)
		if e != nil {
			return e
		}
		v, e := page(p)
		if e != nil || !slices.Equal(chunk, v) || p.Tag != tag {
			return unsafe
		}
	}
	same, e := c.current()
	if e != nil {
		return e
	}
	if !slices.Equal(before.ids, same.ids) || !slices.Equal(before.nets, same.nets) || !slices.Equal(before.base.R, same.base.R) {
		return errors.New("concurrent ACL change")
	}
	next = append(slices.Clone(created), before.base.ACLIndex)
	if e = c.attach(next); e != nil {
		return e
	}
	after, e := c.current()
	if e != nil {
		return e
	}
	if !slices.Equal(next, after.ids) || !slices.Equal(after.nets, l.nets) || !slices.Equal(before.base.R, after.base.R) {
		return unsafe
	}
	if e = persist(); e != nil {
		return e
	}
	committed = true
	return c.release(before.ids[:len(before.ids)-1])
}
