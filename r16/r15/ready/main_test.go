// SPDX-License-Identifier: Apache-2.0
package main

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"
)

func TestReadiness(t *testing.T) {
	for name, p := range cards {
		up := fmt.Sprintf("Checking status of device qat_dev0\n qat_dev0 - type: %s,  inst_id: 0,  node_id: 0,  bsf: %s, #accel: 3 #engines: %s state: up\r\n", p.family, p.bdf, p.engines)
		down := strings.Replace(up, "state: up", "state: down", 1)
		for _, tt := range []struct {
			name             string
			states           []string
			fail, startError bool
			starts           int
		}{
			{"already up", []string{up}, false, false, 0},
			{"delayed", []string{"err", "", down, down, up}, false, false, 1},
			{"command error", []string{down, up}, true, true, 1},
			{"never ready", []string{down}, true, false, 1},
			{"missing", []string{"err"}, true, false, 0},
			{"wrong address", []string{strings.Replace(down, p.bdf, "0000:02:00.0", 1)}, true, false, 0},
			{"wrong model", []string{strings.Replace(down, p.family, "c4xxx", 1)}, true, false, 0},
			{"short engines", []string{strings.Replace(up, "#engines: "+p.engines, "#engines: 2", 1)}, true, false, 0},
			{"duplicate", []string{up + up}, true, false, 0},
			{"bad status", []string{"qat_dev0 - unknown"}, true, false, 0},
		} {
			t.Run(name+"/"+tt.name, func(t *testing.T) {
				ctx, cancel := context.WithTimeout(context.Background(), time.Second)
				defer cancel()
				n, starts := 0, 0
				mock := func(_ context.Context, action string) (string, error) {
					if action == "up" {
						starts++
						if tt.startError {
							return "", fmt.Errorf("startup failed")
						}
						return "", nil
					}
					if n == len(tt.states) {
						cancel()
						return "", fmt.Errorf("deadline")
					}
					raw := tt.states[n]
					n++
					if raw == "err" {
						return "", fmt.Errorf("unavailable")
					}
					return raw, nil
				}
				if err := wait(ctx, p, mock, 0); (err != nil) != tt.fail || starts != tt.starts {
					t.Fatalf("err %v starts %d", err, starts)
				}
			})
		}
	}
}
