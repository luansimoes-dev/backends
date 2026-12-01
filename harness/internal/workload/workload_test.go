package workload

import "testing"

func TestOpeningIsDeterministic(t *testing.T) {
	a, b := NewGame(42, "g"), NewGame(42, "g")
	for i, move := range a.ValidOpening() {
		other := b.ValidOpening()[i]
		if move.From.Row != other.From.Row || move.From.Col != other.From.Col || move.To.Row != other.To.Row || move.To.Col != other.To.Col {
			t.Fatalf("move %d differs", i)
		}
	}
}
