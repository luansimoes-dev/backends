package verifier

import (
	pb "shogi-harness/gen/shogipb"
	"testing"
)

func TestValidateHistory(t *testing.T) {
	h := []*pb.MoveRecord{{MoveNumber: 1}, {MoveNumber: 2}}
	if e := ValidateHistory(3, 2, h); len(e) != 0 {
		t.Fatal(e)
	}
	if e := ValidateHistory(1, 2, h); len(e) == 0 {
		t.Fatal("expected version invariant failure")
	}
	if e := ValidateHistory(3, 2, []*pb.MoveRecord{{MoveNumber: 2}, {MoveNumber: 2}}); len(e) == 0 {
		t.Fatal("expected sequence failure")
	}
	if e := ValidateHistory(3, 2, []*pb.MoveRecord{{MoveNumber: 1, RequestId: "r"}, {MoveNumber: 2, RequestId: "r"}}); len(e) == 0 {
		t.Fatal("expected request_id uniqueness failure")
	}
}
