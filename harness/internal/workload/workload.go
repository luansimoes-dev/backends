package workload

import (
	"fmt"
	"math/rand"
	pb "shogi-harness/gen/shogipb"
)

type Game struct {
	ID, Sente, Gote string
	Version         uint64
	Turn            pb.Side
	RNG             *rand.Rand
}

func NewGame(seed int64, id string) *Game {
	return &Game{ID: id, Sente: "sente-" + id, Gote: "gote-" + id, Turn: pb.Side_SENTE, RNG: rand.New(rand.NewSource(seed))}
}
func (g *Game) Create() *pb.CreateGameRequest {
	return &pb.CreateGameRequest{RequestId: fmt.Sprintf("%s-create", g.ID), GameId: g.ID, TimeControlId: "10_2"}
}
func (g *Game) Join(side pb.Side) *pb.JoinGameRequest {
	p := g.Gote
	if side == pb.Side_SENTE {
		p = g.Sente
	}
	return &pb.JoinGameRequest{Meta: &pb.RequestMeta{RequestId: fmt.Sprintf("%s-join-%d", g.ID, side), GameId: g.ID, ExpectedVersion: &g.Version}, PlayerId: p, Side: side, DisplayName: "Harness"}
}

// ValidOpening returns deterministic pawn pushes that avoid accidental captures/checks.
func (g *Game) ValidOpening() []*pb.MoveRequest {
	out := make([]*pb.MoveRequest, 0, 8)
	positions := []uint32{4, 3, 5, 2}
	for i, c := range positions {
		side := pb.Side_SENTE
		player := g.Sente
		from, to := uint32(6), uint32(5)
		if i%2 == 1 {
			side = pb.Side_GOTE
			player = g.Gote
			from, to = 2, 3
		}
		out = append(out, &pb.MoveRequest{Meta: &pb.RequestMeta{RequestId: fmt.Sprintf("%s-move-%d", g.ID, i), GameId: g.ID, ExpectedVersion: &g.Version}, PlayerId: player, From: &pb.Position{Row: from, Col: c}, To: &pb.Position{Row: to, Col: c}, Promote: false})
		_ = side
	}
	return out
}
