package scenarios

import (
	"context"
	"fmt"
	pb "shogi-harness/gen/shogipb"
	"shogi-harness/internal/client"
	"shogi-harness/internal/faults"
	"shogi-harness/internal/metrics"
	"shogi-harness/internal/verifier"
	"shogi-harness/internal/workload"
	"sync"
	"time"

	"google.golang.org/grpc/codes"
)

type Config struct {
	Name               string
	Games, Concurrency int
	Duration, Warmup   time.Duration
	Seed               int64
	Fault              faults.Injector
	GoldenRoot         string
}

func Run(ctx context.Context, c *client.Pool, cfg Config, rec *metrics.Recorder) error {
	switch cfg.Name {
	case "smoke":
		return Smoke(ctx, c, rec, cfg.Seed)
	case "golden":
		return GoldenRunner{Root: cfg.GoldenRoot, Client: c}.Run(ctx)
	case "normal":
		return Normal(ctx, c, rec, cfg)
	case "thundering_herd":
		return Herd(ctx, c, rec, cfg)
	case "fail_stop", "split_brain", "runtime_crash":
		return FaultScenario(ctx, c, rec, cfg)
	default:
		return fmt.Errorf("unknown scenario %q", cfg.Name)
	}
}
func Smoke(ctx context.Context, c *client.Pool, r *metrics.Recorder, seed int64) error {
	g := workload.NewGame(seed, "smoke")
	t := time.Now()
	_, node, e := c.CreateGame(ctx, g.Create())
	record(r, "CreateGame", g.ID, g.Create().RequestId, node, t, e, 0, 0, "measure")
	if e != nil {
		return e
	}
	for _, side := range []pb.Side{pb.Side_SENTE, pb.Side_GOTE} {
		t = time.Now()
		req := g.Join(side)
		resp, node, e := c.JoinGame(ctx, req)
		record(r, "JoinGame", g.ID, req.Meta.RequestId, node, t, e, g.Version, version(resp), "measure")
		if e != nil {
			return e
		}
		g.Version = version(resp)
	}
	t = time.Now()
	req := &pb.MoveRequest{Meta: &pb.RequestMeta{RequestId: "smoke-move", GameId: g.ID, ExpectedVersion: &g.Version}, PlayerId: g.Sente, From: &pb.Position{Row: 6, Col: 4}, To: &pb.Position{Row: 5, Col: 4}}
	resp, node, e := c.Move(ctx, req)
	record(r, "Move", g.ID, req.Meta.RequestId, node, t, e, g.Version, version(resp), "measure")
	return e
}
func Normal(ctx context.Context, c *client.Pool, r *metrics.Recorder, cfg Config) error {
	games := make([]*workload.Game, 0, cfg.Games)
	for i := 0; i < cfg.Games; i++ {
		games = append(games, workload.NewGame(cfg.Seed+int64(i), fmt.Sprintf("normal-%04d", i)))
		if e := SmokeGame(ctx, c, r, games[len(games)-1], "warmup"); e != nil {
			return e
		}
	}
	r.Event("measurement_started", map[string]interface{}{"games": cfg.Games})
	deadline := time.NewTimer(cfg.Duration)
	defer deadline.Stop()
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-deadline.C:
			return nil
		default:
			for _, g := range games {
				t := time.Now()
				resp, node, e := c.GetState(ctx, &pb.GetStateRequest{GameId: g.ID})
				record(r, "GetState", g.ID, "", node, t, e, g.Version, version(resp), "measure")
				if e == nil {
					g.Version = version(resp)
				}
			}
			time.Sleep(10 * time.Millisecond)
		}
	}
}
func SmokeGame(ctx context.Context, c *client.Pool, r *metrics.Recorder, g *workload.Game, phase string) error {
	t := time.Now()
	resp, node, e := c.CreateGame(ctx, g.Create())
	record(r, "CreateGame", g.ID, g.Create().RequestId, node, t, e, 0, version(resp), phase)
	if e != nil {
		return e
	}
	for _, side := range []pb.Side{pb.Side_SENTE, pb.Side_GOTE} {
		t = time.Now()
		q := g.Join(side)
		resp, node, e = c.JoinGame(ctx, q)
		record(r, "JoinGame", g.ID, q.Meta.RequestId, node, t, e, g.Version, version(resp), phase)
		if e != nil {
			return e
		}
		g.Version = version(resp)
	}
	return nil
}
func Herd(ctx context.Context, c *client.Pool, r *metrics.Recorder, cfg Config) error {
	var wg sync.WaitGroup
	start := make(chan struct{})
	errs := make(chan error, cfg.Games)
	for i := 0; i < cfg.Games; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			<-start
			if err := SmokeGame(ctx, c, r, workload.NewGame(cfg.Seed+int64(i), fmt.Sprintf("herd-%04d", i)), "measure"); err != nil {
				errs <- fmt.Errorf("thundering-herd game %d: %w", i, err)
			}
		}(i)
	}
	close(start)
	wg.Wait()
	close(errs)
	for err := range errs {
		return err
	}
	return nil
}
func FaultScenario(ctx context.Context, c *client.Pool, r *metrics.Recorder, cfg Config) error {
	games := make([]*workload.Game, 0, cfg.Games)
	for i := 0; i < cfg.Games; i++ {
		g := workload.NewGame(cfg.Seed+int64(i), fmt.Sprintf("%s-%04d", cfg.Name, i))
		if err := SmokeGame(ctx, c, r, g, "warmup"); err != nil {
			return err
		}
		games = append(games, g)
	}
	r.Event("fault_injection_started", map[string]interface{}{"scenario": cfg.Name, "affected_games_count": len(games)})
	r.SetMetric("affected_games_count", float64(len(games)))
	faultAt := time.Now()
	if cfg.Fault != nil {
		if e := cfg.Fault.Inject(ctx); e != nil {
			return e
		}
		r.Event("fault_injected", map[string]interface{}{"phase": "during_fault"})
	}
	probeCtx, stopProbes := context.WithCancel(ctx)
	var probeWG sync.WaitGroup
	if cfg.Fault != nil && len(games) > 0 {
		probeWG.Add(1)
		go func() {
			defer probeWG.Done()
			for i := 0; ; i++ {
				select {
				case <-probeCtx.Done():
					return
				default:
				}
				game := games[i%len(games)]
				started := time.Now()
				response, node, err := c.GetState(probeCtx, &pb.GetStateRequest{GameId: game.ID})
				record(r, "GetState", game.ID, "", node, started, err, game.Version, version(response), "fault")
				select {
				case <-probeCtx.Done():
					return
				case <-time.After(100 * time.Millisecond):
				}
			}
		}()
	}
	if cfg.Fault != nil {
		if e := cfg.Fault.Recover(ctx); e != nil {
			stopProbes()
			probeWG.Wait()
			return e
		}
		r.Event("fault_healed", nil)
	}
	stopProbes()
	probeWG.Wait()
	recovered := make([]float64, 0, len(games))
	conflicts := 0
	for _, g := range games {
		deadline := time.NewTimer(15 * time.Second)
		var ok bool
		for !ok {
			select {
			case <-ctx.Done():
				deadline.Stop()
				return ctx.Err()
			case <-deadline.C:
				deadline.Stop()
				return fmt.Errorf("%s did not recover", g.ID)
			default:
				resp, node, e := c.Reconnect(ctx, &pb.ReconnectRequest{GameId: g.ID, PlayerId: g.Sente, LastSeenVersion: g.Version})
				record(r, "Reconnect", g.ID, "", node, time.Now(), e, g.Version, version(resp), "recovery")
				if e == nil && resp.GetSuccess() && resp.GetState() != nil {
					ok = true
					recovered = append(recovered, float64(time.Since(faultAt).Microseconds())/1000)
				} else {
					time.Sleep(100 * time.Millisecond)
				}
			}
			if ok {
				break
			}
		}
		deadline.Stop()
		if !ok {
			return fmt.Errorf("%s did not recover", g.ID)
		}
		auditDeadline := time.Now().Add(15 * time.Second)
		report, e := verifier.Audit(ctx, c, g.ID)
		for e != nil && (client.Code(e) == codes.Unavailable || client.Code(e) == codes.DeadlineExceeded) &&
			time.Now().Before(auditDeadline) {
			select {
			case <-ctx.Done():
				return ctx.Err()
			case <-time.After(100 * time.Millisecond):
			}
			report, e = verifier.Audit(ctx, c, g.ID)
		}
		if e != nil {
			conflicts++
			r.Event("integrity_error", map[string]interface{}{"game_id": g.ID, "error": e.Error()})
			_ = report
		}
	}
	if len(recovered) > 0 {
		r.SetMetric("recovery_time_ms", metrics.Percentile(recovered, .50))
		r.SetMetric("recovery_time_p50_ms", metrics.Percentile(recovered, .50))
		r.SetMetric("recovery_time_p95_ms", metrics.Percentile(recovered, .95))
		r.SetMetric("recovery_time_max_ms", metrics.Percentile(recovered, 1))
	}
	r.SetMetric("state_conflicts_detected", float64(conflicts))
	return nil
}
func record(r *metrics.Recorder, method, game, id, node string, start time.Time, e error, expected, result uint64, phase string) {
	code := uint64(codes.OK)
	if e != nil {
		code = uint64(client.Code(e))
	}
	r.Add(metrics.Request{TimestampNS: start.UnixNano(), GameID: game, RequestID: id, RPCMethod: method, TargetNode: node, LatencyUS: time.Since(start).Microseconds(), StatusCode: code, ExpectedVersion: expected, ResultingVersion: result, Phase: phase})
}
func version(r *pb.GameResponse) uint64 {
	if r == nil || r.GetState() == nil {
		return 0
	}
	return r.GetState().GetVersion()
}
