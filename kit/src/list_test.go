package main

import (
	"encoding/json"
	a "go.fd.io/govpp/binapi/acl"
	"net/netip"
	"slices"
	"testing"
)

func input(deny, exc string) []byte {
	r, _ := json.Marshal(map[string]any{"deny": deny, "except": exc, "created": 1000000})
	return r
}
func TestParser(t *testing.T) {
	for _, row := range []string{"", "bad", "10.0.0.1", "::1", "fe80::/10", "224.0.0.0/4", "198.19.0.0/29", "203.0.113.1/24", "::ffff:10.0.0.1", "0.0.0.0/0", "192.168.7.0/24", "2001:db8::/31"} {
		if _, e := parse(input(row, "")); e == nil {
			t.Fatal(row)
		}
	}
	for _, s := range []string{"{}", "null", string(input("192.0.2.1", "")) + "{}", `{"deny":"192.0.2.1","created":12,"created":10,"except":""}`, `{"deny":"192.0.2.1","created":12.3,"except":""}`} {
		if _, e := parse([]byte(s)); e == nil {
			t.Fatal(s)
		}
	}
	l, e := parse(input("198.19.0.0/29 #test\n192.0.2.0/25\n192.0.2.128/25\n2001:db8::/126\n192.0.2.2", "198.19.0.2\n2001:db8::1"))
	if e != nil || !slices.Equal(l.nets, prefixes("192.0.2.0/24 198.19.0.0/31 198.19.0.3/32 198.19.0.4/30 2001:db8::/128 2001:db8::2/127")) {
		t.Fatal(e, l)
	}
}
func TestCandidate(t *testing.T) {
	old := &list{stamp: 1000000, raw: []byte("saved"), nets: make([]netip.Prefix, 10)}
	for _, x := range []struct {
		s      int64
		n      int
		accept bool
	}{{1000001, 8, true}, {1000001, 7, false}, {1000301, 10, false}, {1000000, 10, false}, {5, 10, false}} {
		pending := &list{stamp: x.s, nets: make([]netip.Prefix, x.n)}
		choice, _ := selectList(old, pending, 1000000)
		if (choice == pending) != x.accept {
			t.Fatal(x)
		}
	}
}
func TestOwnership(t *testing.T) {
	p := &a.ACLDetails{Tag: "LBF1-123456789abcdef0-0", R: rules(prefixes("192.0.2.0/24 2001:db8::/32"))}
	if _, e := page(p); e != nil {
		t.Fatal(e)
	}
	p.R[0].IsPermit = 1
	if _, e := page(p); e == nil {
		t.Fatal("permit")
	}
	p.R[0].IsPermit = 0
	p.Tag = "LABLAN"
	if _, e := page(p); e == nil {
		t.Fatal("base ACL")
	}
}

func TestExactGuard(t *testing.T) {
	p := guardRules()
	if !isGuard(p) || len(p.R) != 2 || p.R[0].DstPrefix.String() != "0.0.0.0/0" || p.R[1].DstPrefix.String() != "::/0" {
		t.Fatal("dual stack guard")
	}
	p.R[1].IsPermit = 1
	if isGuard(p) {
		t.Fatal("permit accepted as guard")
	}
	p = guardRules()
	p.Tag = "other"
	if isGuard(p) {
		t.Fatal("foreign guard")
	}
	c := client{}
	for _, v := range [][2]string{{"eth0", "0"}, {"eth5", "-1"}, {"eth5", "4294967295"}} {
		if c.bind("eth5", v[0], v[1]) != unsafe {
			t.Fatal("invalid binding")
		}
	}
}
