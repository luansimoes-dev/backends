package verifier

import (
	"context"
	"fmt"
	pb "shogi-harness/gen/shogipb"
	"shogi-harness/internal/client"
)

type Report struct {
	GameID       string
	Version      uint64
	MoveCount    uint32
	HistoryCount int
	Errors       []string
}

func ValidateHistory(version uint64, moveCount uint32, history []*pb.MoveRecord) []string {
	var errors []string
	seen := map[uint32]bool{}
	seenRequests := map[string]bool{}
	for i, m := range history {
		if seen[m.GetMoveNumber()] {
			errors = append(errors, fmt.Sprintf("duplicate move number %d", m.GetMoveNumber()))
		}
		seen[m.GetMoveNumber()] = true
		if requestID := m.GetRequestId(); requestID != "" {
			if seenRequests[requestID] {
				errors = append(errors, fmt.Sprintf("duplicate request_id %q", requestID))
			}
			seenRequests[requestID] = true
		}
		if uint32(i+1) != m.GetMoveNumber() {
			errors = append(errors, fmt.Sprintf("history move number %d at index %d", m.GetMoveNumber(), i+1))
		}
	}
	if int(moveCount) != len(history) {
		errors = append(errors, fmt.Sprintf("move_count=%d history=%d", moveCount, len(history)))
	}
	if version < uint64(moveCount) {
		errors = append(errors, fmt.Sprintf("version=%d below move_count=%d", version, moveCount))
	}
	return errors
}

func Audit(ctx context.Context, c *client.Pool, gameID string) (Report, error) {
	r := Report{GameID: gameID}
	state, _, e := c.GetState(ctx, &pb.GetStateRequest{GameId: gameID})
	if e != nil {
		return r, e
	}
	if state.GetState() == nil {
		return r, fmt.Errorf("%s: missing state", gameID)
	}
	r.Version = state.GetState().GetVersion()
	r.MoveCount = state.GetState().GetMoveCount()
	h, _, e := c.GetHistory(ctx, &pb.GetHistoryRequest{GameId: gameID, FromMoveNumber: 1, Limit: 0})
	if e != nil {
		return r, e
	}
	r.HistoryCount = len(h.GetMoves())
	r.Errors = append(r.Errors, ValidateHistory(r.Version, r.MoveCount, h.GetMoves())...)
	if len(r.Errors) > 0 {
		return r, fmt.Errorf("%s: %v", gameID, r.Errors)
	}
	return r, nil
}
