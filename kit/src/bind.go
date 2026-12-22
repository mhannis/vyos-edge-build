package main

import (
	"errors"
	a "go.fd.io/govpp/binapi/acl"
	"slices"
	"strconv"
)

const guardTag = "LBF-BOOT-DENY"

func guardRules() *a.ACLDetails {
	return &a.ACLDetails{Tag: guardTag, R: rules(prefixes("0.0.0.0/0 ::/0"))}
}
func isGuard(p *a.ACLDetails) bool {
	return p.Tag == guardTag && slices.Equal(p.R, guardRules().R)
}

// VyOS creates the base ACL but leaves its first attachment to this operation.
// Keep an explicit deny before the base until all pages have been verified.
func (c *client) bind(lan, iface, index string) error {
	n, err := strconv.ParseUint(index, 10, 32)
	if err != nil || n == all || iface != lan {
		return unsafe
	}
	id := uint32(n)
	b, err := c.get(id)
	if err != nil {
		return err
	}
	if !isBase(b) {
		return unsafe
	}
	ids, err := c.ids()
	if err != nil {
		return err
	}
	if len(ids) != 0 {
		if ids[len(ids)-1] != id {
			return unsafe
		}
		return nil // current() validates every page before any subsequent write.
	}
	var reply a.ACLAddReplaceReply
	if err = c.ch.SendRequest(&a.ACLAddReplace{ACLIndex: all, Tag: guardTag, R: guardRules().R}).ReceiveReply(&reply); err != nil {
		return err
	}
	g := reply.ACLIndex
	if g == all || g == id {
		return unsafe
	}
	p, err := c.get(g)
	if err != nil {
		return err
	}
	if !isGuard(p) {
		return unsafe
	}
	if ids, err = c.ids(); err != nil || len(ids) != 0 {
		return errors.Join(unsafe, err, c.release([]uint32{g}))
	}
	if err = c.attach([]uint32{g, id}); err != nil {
		return errors.Join(err, c.release([]uint32{g}))
	}
	return nil
}
