package scenarios

import (
	"path/filepath"
	"testing"
)

func TestLoadGoldenManifestScenario(t *testing.T) {
	p := filepath.Join("..", "..", "..", "benchmark", "benchmark", "golden", "scenarios", "G14_duplicate_request.json")
	s, e := LoadGolden(p)
	if e != nil {
		t.Fatal(e)
	}
	if s.ID != "G14_duplicate_request" {
		t.Fatalf("id=%s", s.ID)
	}
	if len(s.Setup) != 3 {
		t.Fatalf("setup=%d", len(s.Setup))
	}
}
