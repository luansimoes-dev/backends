package client

import (
	"context"
	"fmt"
	"sync/atomic"
	"time"

	pb "shogi-harness/gen/shogipb"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/credentials/insecure"
	"google.golang.org/grpc/status"
)

type Pool struct {
	conns []*grpc.ClientConn
	stubs []pb.ShogiServiceClient
	next  atomic.Uint64
}

func NewPool(ctx context.Context, targets []string) (*Pool, error) {
	p := &Pool{}
	for _, target := range targets {
		conn, err := grpc.NewClient(target, grpc.WithTransportCredentials(insecure.NewCredentials()))
		if err != nil {
			p.Close()
			return nil, fmt.Errorf("connect %s: %w", target, err)
		}
		p.conns = append(p.conns, conn)
		p.stubs = append(p.stubs, pb.NewShogiServiceClient(conn))
	}
	if len(p.stubs) == 0 {
		return nil, fmt.Errorf("no gRPC targets")
	}
	return p, nil
}

func (p *Pool) Close() error {
	for _, c := range p.conns {
		_ = c.Close()
	}
	return nil
}
func (p *Pool) Target() string { return fmt.Sprintf("node-%d", p.next.Load()%uint64(len(p.stubs))) }
func (p *Pool) stub() (pb.ShogiServiceClient, string) {
	i := p.next.Add(1) - 1
	return p.stubs[i%uint64(len(p.stubs))], fmt.Sprintf("node-%d", i%uint64(len(p.stubs)))
}
func (p *Pool) Ping(ctx context.Context, gameID string) (*pb.PingResponse, string, error) {
	s, n := p.stub()
	r, e := s.Ping(ctx, &pb.PingRequest{GameId: gameID})
	return r, n, e
}
func (p *Pool) CreateGame(ctx context.Context, r *pb.CreateGameRequest) (*pb.GameResponse, string, error) {
	s, n := p.stub()
	x, e := s.CreateGame(ctx, r)
	return x, n, e
}
func (p *Pool) JoinGame(ctx context.Context, r *pb.JoinGameRequest) (*pb.GameResponse, string, error) {
	s, n := p.stub()
	x, e := s.JoinGame(ctx, r)
	return x, n, e
}
func (p *Pool) GetState(ctx context.Context, r *pb.GetStateRequest) (*pb.GameResponse, string, error) {
	s, n := p.stub()
	x, e := s.GetState(ctx, r)
	return x, n, e
}
func (p *Pool) Move(ctx context.Context, r *pb.MoveRequest) (*pb.GameResponse, string, error) {
	s, n := p.stub()
	x, e := s.Move(ctx, r)
	return x, n, e
}
func (p *Pool) Drop(ctx context.Context, r *pb.DropRequest) (*pb.GameResponse, string, error) {
	s, n := p.stub()
	x, e := s.Drop(ctx, r)
	return x, n, e
}
func (p *Pool) Resign(ctx context.Context, r *pb.ResignRequest) (*pb.GameResponse, string, error) {
	s, n := p.stub()
	x, e := s.Resign(ctx, r)
	return x, n, e
}
func (p *Pool) GetHistory(ctx context.Context, r *pb.GetHistoryRequest) (*pb.HistoryResponse, string, error) {
	s, n := p.stub()
	x, e := s.GetHistory(ctx, r)
	return x, n, e
}
func (p *Pool) Reconnect(ctx context.Context, r *pb.ReconnectRequest) (*pb.GameResponse, string, error) {
	s, n := p.stub()
	x, e := s.Reconnect(ctx, r)
	return x, n, e
}

func RequestID(seed, gameID string, operation uint64) string {
	return fmt.Sprintf("%s/%s/%08d", seed, gameID, operation)
}
func Expected(v uint64) *uint64 { return &v }
func Deadline(ctx context.Context, timeout time.Duration) (context.Context, context.CancelFunc) {
	return context.WithTimeout(ctx, timeout)
}
func Code(err error) codes.Code {
	if err == nil {
		return codes.OK
	}
	return status.Code(err)
}
