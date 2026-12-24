// SPDX-License-Identifier: Apache-2.0
// One-shot preflight for the dedicated PF. No reset, detach or VF changes.
package main

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"regexp"
	"strings"
	"time"
)

type profile struct{ family, bdf, engines, device string }

var cards = map[string]profile{
	"680":  {"c3xxx", "0000:01:00.0", "6", "0x19e2"},
	"3400": {"c6xx", "0000:b5:00.0", "8", "0x37c8"},
}
var line = regexp.MustCompile(`^qat_dev0 - type: ([a-z0-9]+), inst_id: 0, node_id: -?[0-9]+, bsf: ([0-9a-f:.]+), #accel: [0-9]+ #engines: ([0-9]+) state: (up|down)$`)

func parse(p profile, raw string) (string, error) {
	var state string
	for _, l := range strings.Split(raw, "\n") {
		text := strings.Join(strings.Fields(l), " ")
		if !strings.HasPrefix(text, "qat_dev") {
			continue
		}
		m := line.FindStringSubmatch(text)
		if state != "" || m == nil || m[1] != p.family || m[2] != p.bdf {
			return "", fmt.Errorf("unexpected or ambiguous QAT device status")
		}
		if m[4] == "up" && m[3] != p.engines {
			return "", fmt.Errorf("expected %s engines on %s, got %s", p.engines, p.bdf, m[3])
		}
		state = m[4]
	}
	return state, nil
}

type runFunc func(context.Context, string) (string, error)

func wait(ctx context.Context, p profile, run runFunc, interval time.Duration) error {
	requested := false
	last := "no device status"
	for {
		if ctx.Err() != nil {
			return fmt.Errorf("QAT %s readiness deadline (%s)", p.bdf, last)
		}
		raw, err := run(ctx, "status")
		if err == nil {
			state, bad := parse(p, raw)
			if bad != nil {
				return bad
			}
			switch state {
			case "up":
				return nil
			case "down":
				last = "still down"
				if !requested {
					requested = true
					if _, err = run(ctx, "up"); err != nil {
						return fmt.Errorf("starting QAT %s: %w", p.bdf, err)
					}
				}
			default:
				last = "device not listed"
			}
		} else {
			last = "status failed: " + err.Error()
		}
		select {
		case <-ctx.Done():
			return fmt.Errorf("QAT %s readiness deadline (%s)", p.bdf, last)
		case <-time.After(interval):
		}
	}
}
func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "expected 680 or 3400")
		os.Exit(2)
	}
	p, ok := cards[os.Args[1]]
	if !ok {
		fmt.Fprintln(os.Stderr, "unknown QAT profile")
		os.Exit(2)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
	defer cancel()
	run := func(ctx context.Context, action string) (string, error) {
		path := "/sys/bus/pci/devices/" + p.bdf + "/"
		for n, want := range map[string]string{"vendor": "0x8086", "device": p.device} {
			b, err := os.ReadFile(path + n)
			if err != nil {
				return "", err
			}
			if strings.TrimSpace(string(b)) != want {
				return "", fmt.Errorf("wrong PCI %s on %s", n, p.bdf)
			}
		}
		cmd := exec.CommandContext(ctx, "/usr/sbin/adf_ctl", "qat_dev0", action)
		cmd.Stderr = os.Stderr
		data, err := cmd.Output()
		return string(data), err
	}
	if err := wait(ctx, p, run, 250*time.Millisecond); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	fmt.Printf("QAT ready on %s (%s, %s engines)\n", p.bdf, p.family, p.engines)
}
