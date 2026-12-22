package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"go.fd.io/govpp"
	"os"
	"slices"
	"strings"
	"syscall"
	"time"
)

func lock(path string, wait bool) (*os.File, error) {
	f, e := os.OpenFile(path, os.O_CREATE|os.O_RDWR|syscall.O_NOFOLLOW, 0600)
	if e != nil {
		return nil, e
	}
	flags := syscall.LOCK_EX
	if !wait {
		flags |= syscall.LOCK_NB
	}
	if e = syscall.Flock(int(f.Fd()), flags); e != nil {
		f.Close()
		return nil, e
	}
	return f, nil
}
func text(path string) string {
	v, e := os.ReadFile(path)
	if e != nil {
		return ""
	}
	return strings.TrimSpace(string(v))
}
func refresh(mode string) error {
	if os.Geteuid() != 0 {
		return errors.New("root required")
	}
	syscall.Umask(0077)
	role := text("/etc/qatlab/role")
	id := text("/etc/qatlab/identity")
	_, disabled := os.Lstat("/etc/qatlab/disabled")
	if !os.IsNotExist(disabled) || len(id) != 36 || id != text("/sys/class/dmi/id/product_uuid") || text(run+"profile") != "qat" {
		return errors.New("identity or profile mismatch")
	}
	lan := "eth5"
	if role == "3400" {
		lan = "eth6"
	} else if role != "a" && role != "b" {
		return errors.New("unknown role")
	}
	for _, d := range []string{"/config/native-lab", "/config/native-lab/feed", "/run/qatlab"} {
		if e := trusted(d, true); e != nil {
			return e
		}
	}
	if e := os.Chdir("/config/native-lab/feed"); e != nil {
		return e
	}
	if e := trusted(".", true); e != nil {
		return e
	}
	for _, n := range []string{"refresh.lock", "filter.lock"} {
		f, e := lock(run+n, mode == "bind")
		if e != nil {
			return e
		}
		defer f.Close()
	}
	conn, e := govpp.Connect("/run/vpp/api.sock")
	if e != nil {
		return e
	}
	defer conn.Disconnect()
	ch, e := conn.NewAPIChannel()
	if e != nil {
		return e
	}
	defer ch.Close()
	c := client{ch: ch}
	if e = c.setup(lan); e != nil {
		return fmt.Errorf("API compatibility: %w", e)
	}
	if mode == "bind" {
		if e = c.bind(lan, os.Args[2], os.Args[3]); e != nil {
			return fmt.Errorf("initial ACL: %w", e)
		}
	}
	old, l, source, e := choose()
	if e != nil {
		return e
	}
	before, e := c.current()
	if e != nil {
		return fmt.Errorf("LAN chain: %w", e)
	}
	same := slices.Equal(l.nets, before.nets)
	if mode != "check" {
		e = c.apply(before, l, func() error {
			if source != "new" {
				return nil
			}
			if old != nil {
				if err := write(store+"previous.json", old.raw); err != nil {
					return err
				}
			}
			return write(store+"accepted.json", l.raw)
		})
		if e != nil {
			return fmt.Errorf("update: %w", e)
		}
	}
	now := time.Now().Unix()
	data, _ := json.Marshal(map[string]any{"mode": mode, "source": source, "age": now - l.stamp, "stale": now-l.stamp > stale, "epoch": now,
		"acl": map[string]any{"pages": (len(l.nets) + batch - 1) / batch, "count": len(l.nets), "digest": l.digest, "unchanged": same, "base": before.base.ACLIndex}, "before_pages": len(before.ids) - 1})
	if mode != "check" {
		if e = write(run+"ipfeed-state.json", data); e != nil {
			return e
		}
	}
	fmt.Println(string(data))
	if mode == "check" && !same {
		return errors.New("feed differs from active ACL")
	}
	return nil
}
func main() {
	if !(len(os.Args) == 2 && (os.Args[1] == "check" || os.Args[1] == "refresh") || len(os.Args) == 4 && os.Args[1] == "bind") {
		fmt.Fprintln(os.Stderr, "expected check, refresh or bind LAN BASE_INDEX")
		os.Exit(2)
	}
	if e := refresh(os.Args[1]); e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}
