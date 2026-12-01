package metrics

import "testing"

func TestPercentileDeterministic(t *testing.T) {
	values := []float64{5, 1, 4, 2, 3}
	if got := Percentile(values, .50); got != 3 {
		t.Fatalf("p50 = %v", got)
	}
	if got := Percentile(values, .99); got != 5 {
		t.Fatalf("p99 = %v", got)
	}
}
