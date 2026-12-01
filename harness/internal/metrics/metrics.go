package metrics

import (
	"encoding/csv"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"sort"
	"sync"
	"time"
)

type Request struct {
	TimestampNS      int64  `json:"timestamp_ns"`
	WorkerID         int    `json:"worker_id"`
	GameID           string `json:"game_id"`
	RequestID        string `json:"request_id"`
	RPCMethod        string `json:"rpc_method"`
	TargetNode       string `json:"target_node"`
	LatencyUS        int64  `json:"latency_us"`
	StatusCode       uint64 `json:"status_code"`
	ExpectedVersion  uint64 `json:"expected_version"`
	ResultingVersion uint64 `json:"resulting_version"`
	Phase            string `json:"phase"`
}
type Event struct {
	TimestampNS int64                  `json:"timestamp_ns"`
	Name        string                 `json:"name"`
	Fields      map[string]interface{} `json:"fields,omitempty"`
}
type Sample struct {
	TimestampNS int64   `json:"timestamp_ns"`
	Target      string  `json:"target"`
	CPUPercent  float64 `json:"cpu_percent"`
	RSSBytes    uint64  `json:"rss_bytes"`
	GCCount     uint64  `json:"gc_count"`
}
type Summary struct {
	Backend                 string    `json:"backend"`
	Scenario                string    `json:"scenario"`
	Seed                    string    `json:"seed"`
	StartedAt               time.Time `json:"started_at"`
	FinishedAt              time.Time `json:"finished_at"`
	Requests                int       `json:"requests"`
	Errors                  int       `json:"errors"`
	DuplicateProcessing     int       `json:"duplicate_processing_count"`
	MessageLoss             int       `json:"message_loss_count"`
	ThroughputOpsSec        float64   `json:"throughput_ops_sec"`
	LatencyP50MS            float64   `json:"latency_p50_ms"`
	LatencyP95MS            float64   `json:"latency_p95_ms"`
	LatencyP99MS            float64   `json:"latency_p99_ms"`
	RecoveryTimeMS          float64   `json:"recovery_time_ms"`
	MembershipConvergenceMS float64   `json:"membership_convergence_ms"`
	PeakMemoryMB            float64   `json:"peak_memory_mb"`
	AvgCPUPercent           float64   `json:"avg_cpu_percent"`
	AffectedGamesCount      int       `json:"affected_games_count"`
	StateConflictsDetected  int       `json:"state_conflicts_detected"`
	RecoveryP50MS           float64   `json:"recovery_time_p50_ms"`
	RecoveryP95MS           float64   `json:"recovery_time_p95_ms"`
	RecoveryMaxMS           float64   `json:"recovery_time_max_ms"`
}
type Recorder struct {
	mu         sync.Mutex
	requests   []Request
	events     []Event
	samples    []Sample
	latencies  []float64
	errors     int
	duplicates int
	losses     int
	metadata   map[string]float64
}

func New() *Recorder { return &Recorder{metadata: map[string]float64{}} }
func (r *Recorder) SetMetric(name string, value float64) {
	r.mu.Lock()
	r.metadata[name] = value
	r.mu.Unlock()
}
func (r *Recorder) Add(q Request) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.requests = append(r.requests, q)
	r.latencies = append(r.latencies, float64(q.LatencyUS)/1000)
	if q.StatusCode != 0 {
		r.errors++
	}
}
func (r *Recorder) Event(name string, fields map[string]interface{}) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.events = append(r.events, Event{time.Now().UnixNano(), name, fields})
}
func (r *Recorder) Sample(s Sample) { r.mu.Lock(); r.samples = append(r.samples, s); r.mu.Unlock() }
func (r *Recorder) IncDuplicate()   { r.mu.Lock(); r.duplicates++; r.mu.Unlock() }
func (r *Recorder) IncLoss()        { r.mu.Lock(); r.losses++; r.mu.Unlock() }
func Percentile(values []float64, p float64) float64 {
	if len(values) == 0 {
		return 0
	}
	x := append([]float64(nil), values...)
	sort.Float64s(x)
	idx := int(math.Ceil(p*float64(len(x)))) - 1
	if idx < 0 {
		idx = 0
	}
	if idx >= len(x) {
		idx = len(x) - 1
	}
	return x[idx]
}
func (r *Recorder) Summary(start, end time.Time, backend, scenario, seed string) Summary {
	r.mu.Lock()
	defer r.mu.Unlock()
	seconds := end.Sub(start).Seconds()
	s := Summary{Backend: backend, Scenario: scenario, Seed: seed, StartedAt: start, FinishedAt: end, Requests: len(r.requests), Errors: r.errors, DuplicateProcessing: r.duplicates, MessageLoss: r.losses, ThroughputOpsSec: float64(len(r.requests)) / seconds, LatencyP50MS: Percentile(r.latencies, .50), LatencyP95MS: Percentile(r.latencies, .95), LatencyP99MS: Percentile(r.latencies, .99)}
	if v := r.metadata["affected_games_count"]; v > 0 {
		s.AffectedGamesCount = int(v)
	}
	if v := r.metadata["state_conflicts_detected"]; v > 0 {
		s.StateConflictsDetected = int(v)
	}
	s.RecoveryTimeMS = r.metadata["recovery_time_ms"]
	s.RecoveryP50MS = r.metadata["recovery_time_p50_ms"]
	s.RecoveryP95MS = r.metadata["recovery_time_p95_ms"]
	s.RecoveryMaxMS = r.metadata["recovery_time_max_ms"]
	s.MembershipConvergenceMS = r.metadata["membership_convergence_ms"]
	return s
}
func (r *Recorder) Write(dir string, summary Summary) error {
	if err := os.MkdirAll(dir, 0755); err != nil {
		return err
	}
	b, _ := json.MarshalIndent(summary, "", "  ")
	if err := os.WriteFile(dir+"/summary.json", b, 0644); err != nil {
		return err
	}
	if err := writeJSONL(dir+"/events.jsonl", r.events); err != nil {
		return err
	}
	if err := writeCSV(dir+"/requests.csv", r.requests); err != nil {
		return err
	}
	return writeCSV(dir+"/resources.csv", r.samples)
}
func writeJSONL(path string, values interface{}) error {
	f, e := os.Create(path)
	if e != nil {
		return e
	}
	defer f.Close()
	enc := json.NewEncoder(f)
	switch xs := values.(type) {
	case []Event:
		for _, x := range xs {
			if e = enc.Encode(x); e != nil {
				return e
			}
		}
	}
	return nil
}
func writeCSV(path string, values interface{}) error {
	f, e := os.Create(path)
	if e != nil {
		return e
	}
	defer f.Close()
	w := csv.NewWriter(f)
	switch xs := values.(type) {
	case []Request:
		_ = w.Write([]string{"timestamp_ns", "worker_id", "game_id", "request_id", "rpc_method", "target_node", "latency_us", "status_code", "expected_version", "resulting_version", "phase"})
		for _, x := range xs {
			_ = w.Write([]string{itoa(x.TimestampNS), itoa(int64(x.WorkerID)), x.GameID, x.RequestID, x.RPCMethod, x.TargetNode, itoa(x.LatencyUS), itoa(int64(x.StatusCode)), itoa(int64(x.ExpectedVersion)), itoa(int64(x.ResultingVersion)), x.Phase})
		}
	case []Sample:
		_ = w.Write([]string{"timestamp_ns", "target", "cpu_percent", "rss_bytes", "gc_count"})
		for _, x := range xs {
			_ = w.Write([]string{itoa(x.TimestampNS), x.Target, ftoa(x.CPUPercent), itoa(int64(x.RSSBytes)), itoa(int64(x.GCCount))})
		}
	}
	w.Flush()
	return w.Error()
}
func itoa(v int64) string   { return fmt.Sprintf("%d", v) }
func ftoa(v float64) string { return fmt.Sprintf("%.6f", v) }
