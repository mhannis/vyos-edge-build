package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"go4.org/netipx"
	"io"
	"net/netip"
	"os"
	"strings"
	"syscall"
	"time"
)

const store = "./"
const run = "/run/qatlab/"
const maxBytes = 3000000
const stale = 3 * 86400

type list struct {
	raw    []byte
	stamp  int64
	nets   []netip.Prefix
	digest string
}

func prefixes(s string) []netip.Prefix {
	var p []netip.Prefix
	for _, a := range strings.Fields(s) {
		p = append(p, netip.MustParsePrefix(a))
	}
	return p
}

var lab = prefixes("240.0.0.0/4 198.19.0.0/24 2001:db8::/32 192.0.2.0/24 203.0.113.0/24")
var exclude = prefixes("0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.0.2.0/24 192.88.99.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/3 ::/8 100::/64 2001::/23 2001:db8::/32 2002::/16 3fff::/20 fc00::/7 fe80::/10 ff00::/8")

func ok(p netip.Prefix) bool {
	if !p.IsValid() || p.Masked() != p || p.Addr().Is4In6() || p.Addr().Zone() != "" {
		return false
	}
	for _, s := range lab {
		if s.Contains(p.Addr()) && p.Bits() >= s.Bits() {
			return true
		}
	}
	if !p.Addr().IsGlobalUnicast() || p.Bits() < 8 || p.Addr().Is6() && (p.Bits() < 20 || !netip.MustParsePrefix("2000::/3").Contains(p.Addr())) {
		return false
	}
	for _, s := range exclude {
		if p.Overlaps(s) {
			return false
		}
	}
	return true
}
func parse(raw []byte) (*list, error) {
	bad := errors.New("invalid or unsafe feed")
	if len(raw) > maxBytes {
		return nil, bad
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.UseNumber()
	if t, e := dec.Token(); e != nil || t != json.Delim('{') {
		return nil, bad
	}
	l := &list{raw: raw}
	seen := map[string]bool{}
	var deny, except string
	for dec.More() {
		k, e := dec.Token()
		key, _ := k.(string)
		if e != nil || seen[key] {
			return nil, bad
		}
		seen[key] = true
		v, e := dec.Token()
		if e != nil {
			return nil, bad
		}
		switch key {
		case "created":
			num, yes := v.(json.Number)
			stamp, err := num.Int64()
			if !yes || err != nil || stamp < 1 || stamp > 1e11 {
				return nil, bad
			}
			l.stamp = stamp
		case "deny", "except":
			s, yes := v.(string)
			if !yes || len(s) > 2500000 {
				return nil, bad
			}
			if key == "deny" {
				deny = s
			} else {
				except = s
			}
		default:
			return nil, bad
		}
	}
	if t, e := dec.Token(); len(seen) != 3 || e != nil || t != json.Delim('}') {
		return nil, bad
	}
	if _, e := dec.Token(); e != io.EOF {
		return nil, bad
	}
	var b, x netipx.IPSetBuilder
	for j, src := range []string{deny, except} {
		n := 0
		for line := range strings.SplitSeq(src, "\n") {
			row, _, _ := strings.Cut(line, "#")
			row = strings.TrimSpace(row)
			if row == "" {
				continue
			}
			p, e := netip.ParsePrefix(row)
			if e != nil {
				a, err := netip.ParseAddr(row)
				if err != nil || a.Zone() != "" {
					return nil, bad
				}
				p = netip.PrefixFrom(a, a.BitLen())
			}
			n++
			if !ok(p) || n > 60000 || j == 1 && n > 200 {
				return nil, bad
			}
			if j == 0 {
				b.AddPrefix(p)
			} else {
				x.AddPrefix(p)
			}
		}
	}
	skip, e := x.IPSet()
	if e != nil {
		return nil, bad
	}
	b.RemoveSet(skip)
	result, e := b.IPSet()
	if e != nil || result.Contains(netip.MustParseAddr("198.19.0.2")) {
		return nil, bad
	}
	l.nets = result.Prefixes()
	if len(l.nets) == 0 || len(l.nets) > 60000 {
		return nil, bad
	}
	h := sha256.New()
	for i, p := range l.nets {
		if !ok(p) {
			return nil, bad
		}
		if i > 0 {
			h.Write([]byte("\n"))
		}
		io.WriteString(h, p.String())
	}
	l.digest = fmt.Sprintf("%x", h.Sum(nil)[:8])
	return l, nil
}
func trusted(path string, dir bool) error {
	st, e := os.Lstat(path)
	if e != nil {
		return e
	}
	if st.Sys().(*syscall.Stat_t).Uid != 0 || st.Mode().Perm()&0022 != 0 || st.IsDir() != dir || !dir && !st.Mode().IsRegular() {
		return errors.New("untrusted store")
	}
	return nil
}
func read(path string) (*list, error) {
	if e := trusted(path, false); e != nil {
		return nil, e
	}
	f, e := os.OpenFile(path, os.O_RDONLY|syscall.O_NOFOLLOW, 0)
	if e != nil {
		return nil, e
	}
	defer f.Close()
	raw, e := io.ReadAll(io.LimitReader(f, maxBytes+1))
	if e != nil {
		return nil, e
	}
	return parse(raw)
}
func write(path string, raw []byte) error {
	i := strings.LastIndexByte(path, '/')
	dir := path[:i]
	f, e := os.CreateTemp(dir, ".pending-")
	if e != nil {
		return e
	}
	defer os.Remove(f.Name())
	if _, e = f.Write(raw); e == nil {
		e = f.Sync()
	}
	closeErr := f.Close()
	if e != nil {
		return e
	}
	if closeErr != nil {
		return closeErr
	}
	if e = os.Rename(f.Name(), path); e != nil {
		return e
	}
	d, e := os.Open(dir)
	if e != nil {
		return e
	}
	defer d.Close()
	return d.Sync()
}
func selectList(old, next *list, now int64) (*list, string) {
	if next == nil {
		return old, "invalid or missing"
	}
	if now-next.stamp > stale || next.stamp > now+300 {
		return old, "outside time window"
	}
	if old != nil {
		if bytes.Equal(old.raw, next.raw) {
			return old, "current"
		}
		if next.stamp <= old.stamp || len(next.nets)*5 < len(old.nets)*4 {
			return old, "older or short"
		}
	}
	return next, "new"
}
func choose() (*list, *list, string, error) {
	old, e := read(store + "accepted.json")
	if e != nil && !os.IsNotExist(e) {
		return nil, nil, "", errors.New("check accepted file")
	}
	next, _ := read(store + "candidate.json")
	selected, source := selectList(old, next, time.Now().Unix())
	if selected == nil {
		return nil, nil, "", errors.New("no valid feed")
	}
	return old, selected, source, nil
}
