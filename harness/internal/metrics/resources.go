package metrics

import (
	"context"
	"os"
	"strconv"
	"strings"
	"time"
)

// SampleProcess periodically records Linux /proc RSS. CPU is intentionally left
// to callers when a container/runtime exposes a more precise counter.
func SampleProcess(ctx context.Context, rec *Recorder, pid int, target string, interval time.Duration) {
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case now := <-ticker.C:
			rss := readRSS(pid)
			rec.Sample(Sample{TimestampNS: now.UnixNano(), Target: target, RSSBytes: rss})
		}
	}
}
func readRSS(pid int) uint64 {
	b, e := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/status")
	if e != nil {
		return 0
	}
	for _, line := range strings.Split(string(b), "\n") {
		f := strings.Fields(line)
		if len(f) >= 2 && f[0] == "VmRSS:" {
			n, _ := strconv.ParseUint(f[1], 10, 64)
			return n * 1024
		}
	}
	return 0
}
