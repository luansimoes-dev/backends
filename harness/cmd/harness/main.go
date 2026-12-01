package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"shogi-harness/internal/client"
	"shogi-harness/internal/faults"
	"shogi-harness/internal/metrics"
	"shogi-harness/internal/scenarios"
	"strconv"
	"strings"
	"time"

	"gopkg.in/yaml.v3"
)

type config struct {
	Backend     string        `json:"backend" yaml:"backend"`
	Target      string        `json:"target" yaml:"target"`
	Targets     string        `json:"targets" yaml:"targets"`
	Scenario    string        `json:"scenario" yaml:"scenario"`
	Concurrency int           `json:"concurrency" yaml:"concurrency"`
	Duration    time.Duration `json:"duration" yaml:"duration"`
	Games       int           `json:"games" yaml:"games"`
	Warmup      time.Duration `json:"warmup" yaml:"warmup"`
	Out         string        `json:"out" yaml:"out"`
	FaultCmd    string        `json:"fault_cmd" yaml:"fault_cmd"`
	RecoverCmd  string        `json:"recover_cmd" yaml:"recover_cmd"`
	Nodes       string        `json:"nodes" yaml:"nodes"`
	Seed        int64         `json:"seed" yaml:"seed"`
	GoldenRoot  string        `json:"golden_root" yaml:"golden_root"`
}

func main() {
	var file string
	var c config
	var healthcheck bool
	flag.StringVar(&file, "config", "", "JSON/YAML config")
	flag.StringVar(&c.Backend, "backend", "unknown", "backend name")
	flag.StringVar(&c.Target, "target", "localhost:50051", "gRPC target")
	flag.StringVar(&c.Targets, "targets", "", "comma-separated gRPC targets")
	flag.StringVar(&c.Scenario, "scenario", "smoke", "smoke, golden, normal, thundering_herd, fail_stop, split_brain or runtime_crash")
	flag.IntVar(&c.Concurrency, "concurrency", 1, "worker count")
	flag.DurationVar(&c.Duration, "duration", 10*time.Second, "measurement window")
	flag.IntVar(&c.Games, "games", 1, "number of games")
	flag.DurationVar(&c.Warmup, "warmup", 0, "warmup window")
	flag.StringVar(&c.Out, "out", "results", "output root")
	flag.StringVar(&c.FaultCmd, "fault-cmd", "", "fault command")
	flag.StringVar(&c.RecoverCmd, "recover-cmd", "", "recovery command")
	flag.StringVar(&c.Nodes, "nodes", "", "node labels")
	flag.Int64Var(&c.Seed, "seed", 1, "deterministic seed")
	flag.StringVar(&c.GoldenRoot, "golden-root", "../benchmark/benchmark/golden", "golden fixture directory")
	flag.BoolVar(&healthcheck, "healthcheck", false, "call Ping once on every target and exit")
	flag.Parse()
	if file != "" {
		load(file, &c)
	}
	targets := split(c.Targets)
	if len(targets) == 0 {
		targets = []string{c.Target}
	}
	ctx := context.Background()
	pool, e := client.NewPool(ctx, targets)
	if e != nil {
		fatal(e)
	}
	defer pool.Close()
	if healthcheck {
		for _, target := range targets {
			pingCtx, cancel := context.WithTimeout(ctx, 3*time.Second)
			_, _, pingErr := pool.Ping(pingCtx, "")
			cancel()
			if pingErr != nil {
				fatal(fmt.Errorf("Ping failed for %s: %w", target, pingErr))
			}
		}
		return
	}
	rec := metrics.New()
	start := time.Now()
	rec.Event("experiment_started", map[string]interface{}{"scenario": c.Scenario, "targets": targets, "seed": c.Seed})
	if c.Warmup > 0 {
		rec.Event("warmup_started", nil)
		time.Sleep(c.Warmup)
		rec.Event("warmup_finished", nil)
	}
	var injector faults.Injector = faults.Noop{}
	if c.FaultCmd != "" {
		wait := time.Duration(0)
		if hold := os.Getenv("FAULT_HOLD_SECONDS"); hold != "" {
			seconds, parseErr := strconv.ParseFloat(hold, 64)
			if parseErr != nil || seconds < 0 {
				fatal(fmt.Errorf("invalid FAULT_HOLD_SECONDS %q", hold))
			}
			wait = time.Duration(seconds * float64(time.Second))
		}
		injector = faults.Command{Kill: c.FaultCmd, RecoverCmd: c.RecoverCmd, Wait: wait}
	}
	scenarioErr := scenarios.Run(ctx, pool, scenarios.Config{Name: c.Scenario, Games: c.Games, Concurrency: c.Concurrency, Duration: c.Duration, Warmup: c.Warmup, Seed: c.Seed, Fault: injector, GoldenRoot: c.GoldenRoot}, rec)
	if scenarioErr != nil {
		rec.Event("experiment_error", map[string]interface{}{"error": scenarioErr.Error()})
		fmt.Fprintln(os.Stderr, scenarioErr)
	}
	end := time.Now()
	dir := filepath.Join(c.Out, c.Backend, c.Scenario, strconv.FormatInt(end.Unix(), 10))
	if writeErr := rec.Write(dir, rec.Summary(start, end, c.Backend, c.Scenario, fmt.Sprint(c.Seed))); writeErr != nil {
		fatal(writeErr)
	}
	if scenarioErr != nil {
		os.Exit(1)
	}
}
func split(s string) []string {
	var out []string
	for _, x := range strings.Split(s, ",") {
		if strings.TrimSpace(x) != "" {
			out = append(out, strings.TrimSpace(x))
		}
	}
	return out
}
func load(path string, c *config) {
	b, e := os.ReadFile(path)
	if e != nil {
		fatal(e)
	}
	if strings.HasSuffix(path, ".yaml") || strings.HasSuffix(path, ".yml") {
		e = yaml.Unmarshal(b, c)
	} else {
		e = json.Unmarshal(b, c)
	}
	if e != nil {
		fatal(e)
	}
}
func fatal(e error) { fmt.Fprintln(os.Stderr, e); os.Exit(2) }
