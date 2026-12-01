package scenarios

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	pb "shogi-harness/gen/shogipb"
	"shogi-harness/internal/client"
	"strings"
)

type GoldenRunner struct {
	Root   string
	Client *client.Pool
}
type goldenCase struct {
	ID       string                     `json:"id"`
	Setup    []map[string]interface{}   `json:"setup"`
	Command  json.RawMessage            `json:"command"`
	Expected map[string]json.RawMessage `json:"expected"`
}

func LoadGolden(path string) (goldenCase, error) {
	b, e := os.ReadFile(path)
	if e != nil {
		return goldenCase{}, e
	}
	var s goldenCase
	e = json.Unmarshal(b, &s)
	return s, e
}

func (g GoldenRunner) Run(ctx context.Context) error {
	manifest := filepath.Join(g.Root, "manifest.json")
	var m struct {
		Scenarios []string `json:"golden_scenarios"`
	}
	b, e := os.ReadFile(manifest)
	if e != nil {
		return e
	}
	if e = json.Unmarshal(b, &m); e != nil {
		return e
	}
	for _, name := range m.Scenarios {
		path := filepath.Join(g.Root, "scenarios", name+".json")
		if e := g.runCase(ctx, path); e != nil {
			return fmt.Errorf("%s: %w", name, e)
		}
	}
	return nil
}
func (g GoldenRunner) runCase(ctx context.Context, path string) error {
	s, e := LoadGolden(path)
	if e != nil {
		return e
	}
	id := strings.ReplaceAll(s.ID, "-", "_")
	for i, raw := range s.Setup {
		raw["_ordinal"] = float64(i)
		if _, e = g.exec(ctx, id, raw); e != nil {
			return fmt.Errorf("setup: %w", e)
		}
	}
	if len(s.Command) > 0 && s.Command[0] == '[' {
		var cmds []map[string]interface{}
		if e = json.Unmarshal(s.Command, &cmds); e != nil {
			return e
		}
		var first *pb.GameResponse
		for i, c := range cmds {
			c["_ordinal"] = float64(200 + i)
			r, e := g.exec(ctx, id, c)
			if e != nil {
				return e
			}
			if i == 0 {
				first = r
			} else if first.GetState().GetVersion() != r.GetState().GetVersion() {
				return fmt.Errorf("duplicate request changed version")
			}
		}
		return nil
	}
	var c map[string]interface{}
	if e = json.Unmarshal(s.Command, &c); e != nil {
		return e
	}
	c["_ordinal"] = float64(100)
	r, e := g.exec(ctx, id, c)
	if e != nil {
		return e
	}
	if v, ok := s.Expected["success"]; ok {
		var want bool
		_ = json.Unmarshal(v, &want)
		if r.GetSuccess() != want {
			return fmt.Errorf("success got %v want %v", r.GetSuccess(), want)
		}
	}
	if raw, ok := s.Expected["state"]; ok && r.GetState() != nil {
		var want interface{}
		_ = json.Unmarshal(raw, &want)
		want = replaceGameID(want, id)
		gotState := normalize(stateCanonical(r.GetState()))
		if !matchesExpected(gotState, normalize(want)) {
			return fmt.Errorf("state mismatch: got=%v want=%v", gotState, want)
		}
	}
	if raw, ok := s.Expected["error"]; ok && r.GetError() != nil {
		var x struct {
			Code string `json:"code"`
		}
		_ = json.Unmarshal(raw, &x)
		got := r.GetError().GetCode().String()
		if got == "GAME_FINISHED_ERROR" {
			got = "GAME_FINISHED"
		}
		if got != x.Code {
			return fmt.Errorf("error code got %s want %s", got, x.Code)
		}
	}
	return nil
}
func (g GoldenRunner) exec(ctx context.Context, id string, c map[string]interface{}) (*pb.GameResponse, error) {
	name, _ := c["command"].(string)
	switch name {
	case "CreateGame":
		r, n, e := g.Client.CreateGame(ctx, &pb.CreateGameRequest{RequestId: requestID(c, id, "create"), GameId: id, TimeControlId: stringValue(c["time_control_id"], "10_2"), SeedState: seedState(c["seed_state"])})
		_ = n
		return r, e
	case "JoinGame":
		meta := metaOf(c, id)
		side := enumSide(stringValue(c["side"], "sente"))
		r, n, e := g.Client.JoinGame(ctx, &pb.JoinGameRequest{Meta: meta, PlayerId: stringValue(c["player_id"], "player"), Side: side, DisplayName: stringValue(c["display_name"], "Convidado")})
		_ = n
		return r, e
	case "Move":
		meta := metaOf(c, id)
		r, n, e := g.Client.Move(ctx, &pb.MoveRequest{Meta: meta, PlayerId: stringValue(c["player_id"], "player"), From: pos(c["from"]), To: pos(c["to"]), Promote: boolValue(c["promote"])})
		_ = n
		return r, e
	case "Drop":
		meta := metaOf(c, id)
		r, n, e := g.Client.Drop(ctx, &pb.DropRequest{Meta: meta, PlayerId: stringValue(c["player_id"], "player"), PieceType: enumPiece(stringValue(c["piece_type"], "PAWN")), To: pos(c["to"])})
		_ = n
		return r, e
	case "Resign":
		meta := metaOf(c, id)
		r, n, e := g.Client.Resign(ctx, &pb.ResignRequest{Meta: meta, PlayerId: stringValue(c["player_id"], "player")})
		_ = n
		return r, e
	case "GetState":
		r, n, e := g.Client.GetState(ctx, &pb.GetStateRequest{GameId: id})
		_ = n
		return r, e
	default:
		return nil, fmt.Errorf("unsupported golden command %s", name)
	}
}
func metaOf(c map[string]interface{}, id string) *pb.RequestMeta {
	m := &pb.RequestMeta{RequestId: requestID(c, id, "request"), GameId: id}
	if v, ok := c["expected_version"].(float64); ok {
		x := uint64(v)
		m.ExpectedVersion = &x
	}
	return m
}
func seedState(v interface{}) *pb.GameState {
	m, ok := v.(map[string]interface{})
	if !ok {
		return nil
	}
	s := &pb.GameState{GameId: stringValue(m["game_id"], ""), Version: uint64(number(m["version"])), Phase: enumPhase(stringValue(m["phase"], "waiting")), Turn: enumSide(stringValue(m["turn"], "sente")), MoveCount: uint32(number(m["move_count"])), Board: &pb.Board{}}
	if b, ok := m["board"].(map[string]interface{}); ok {
		s.Board.Squares = seedSquares(b["squares"])
		s.Board.Hands = seedHands(b["hands"])
	}
	if xs, ok := m["players"].([]interface{}); ok {
		for _, x := range xs {
			p, _ := x.(map[string]interface{})
			s.Players = append(s.Players, &pb.PlayerSlot{Side: enumSide(stringValue(p["side"], "sente")), PlayerId: stringValue(p["player_id"], ""), DisplayName: stringValue(p["display_name"], "Convidado"), IsBot: boolValue(p["is_bot"])})
		}
	}
	if tc, ok := m["time_control"].(map[string]interface{}); ok {
		s.TimeControl = &pb.TimeControl{Id: stringValue(tc["id"], "10_2"), InitialSeconds: uint32(number(tc["initial_seconds"])), IncrementSeconds: uint32(number(tc["increment_seconds"]))}
	}
	return s
}
func seedSquares(v interface{}) []*pb.Square {
	var out []*pb.Square
	xs, _ := v.([]interface{})
	for _, x := range xs {
		m, _ := x.(map[string]interface{})
		p, _ := m["piece"].(map[string]interface{})
		owner := stringValue(m["owner"], "")
		typ := stringValue(m["type"], "")
		if p != nil {
			owner = stringValue(p["owner"], owner)
			typ = stringValue(p["type"], typ)
		}
		out = append(out, &pb.Square{Position: &pb.Position{Row: uint32(number(m["row"])), Col: uint32(number(m["col"]))}, Piece: &pb.Piece{Owner: enumSide(owner), Type: enumPiece(typ)}})
	}
	return out
}
func seedHands(v interface{}) []*pb.Hand {
	m, _ := v.(map[string]interface{})
	return []*pb.Hand{{Owner: pb.Side_SENTE, Pieces: seedTypes(m["sente"])}, {Owner: pb.Side_GOTE, Pieces: seedTypes(m["gote"])}}
}
func seedTypes(v interface{}) []pb.PieceType {
	xs, _ := v.([]interface{})
	out := make([]pb.PieceType, 0, len(xs))
	for _, x := range xs {
		out = append(out, enumPiece(stringValue(x, "PAWN")))
	}
	return out
}
func enumPhase(s string) pb.GamePhase {
	switch strings.ToLower(s) {
	case "playing":
		return pb.GamePhase_PLAYING
	case "finished":
		return pb.GamePhase_FINISHED
	}
	return pb.GamePhase_WAITING
}
func number(v interface{}) int {
	switch x := v.(type) {
	case float64:
		return int(x)
	case int:
		return x
	}
	return 0
}
func pos(v interface{}) *pb.Position {
	m, _ := v.(map[string]interface{})
	return &pb.Position{Row: uint32(m["row"].(float64)), Col: uint32(m["col"].(float64))}
}
func stateCanonical(s *pb.GameState) map[string]interface{} {
	out := map[string]interface{}{"game_id": s.GetGameId(), "version": s.GetVersion(), "phase": strings.ToLower(strings.TrimPrefix(s.GetPhase().String(), "GAME_PHASE_")), "turn": strings.ToLower(strings.TrimPrefix(s.GetTurn().String(), "SIDE_")), "winner": nullableEnum(s.GetWinner().String(), "SIDE_UNSPECIFIED"), "result_reason": nullableEnum(s.GetResultReason().String(), "RESULT_REASON_UNSPECIFIED"), "resigned_by": nullableEnum(s.GetResignedBy().String(), "SIDE_UNSPECIFIED"), "timed_out_side": nullableEnum(s.GetTimedOutSide().String(), "SIDE_UNSPECIFIED"), "move_count": s.GetMoveCount()}
	squares := make([]interface{}, 0, len(s.GetBoard().GetSquares()))
	for _, q := range s.GetBoard().GetSquares() {
		squares = append(squares, map[string]interface{}{"row": q.GetPosition().GetRow(), "col": q.GetPosition().GetCol(), "type": lowerEnum(q.GetPiece().GetType().String()), "owner": lowerEnum(q.GetPiece().GetOwner().String())})
	}
	hands := map[string]interface{}{"sente": []interface{}{}, "gote": []interface{}{}}
	for _, h := range s.GetBoard().GetHands() {
		name := strings.ToLower(strings.TrimPrefix(h.GetOwner().String(), "SIDE_"))
		xs := make([]interface{}, 0, len(h.GetPieces()))
		for _, p := range h.GetPieces() {
			xs = append(xs, lowerEnum(p.String()))
		}
		hands[name] = xs
	}
	out["board"] = map[string]interface{}{"squares": squares, "hands": hands}
	players := make([]interface{}, 0, len(s.GetPlayers()))
	for _, p := range s.GetPlayers() {
		players = append(players, map[string]interface{}{"side": lowerEnum(p.GetSide().String()), "player_id": p.GetPlayerId(), "display_name": p.GetDisplayName(), "is_bot": p.GetIsBot()})
	}
	out["players"] = players
	tc := s.GetTimeControl()
	out["time_control"] = map[string]interface{}{"id": tc.GetId(), "initial_seconds": tc.GetInitialSeconds(), "increment_seconds": tc.GetIncrementSeconds()}
	clocks := make([]interface{}, 0, len(s.GetClocks()))
	for _, c := range s.GetClocks() {
		clocks = append(clocks, map[string]interface{}{"side": lowerEnum(c.GetSide().String()), "remaining_seconds": c.GetRemainingSeconds()})
	}
	out["clocks"] = clocks
	return out
}
func lowerEnum(s string) string { return strings.ToLower(strings.TrimPrefix(s, "PIECE_TYPE_")) }
func nullableEnum(s, unspecified string) interface{} {
	if s == unspecified {
		return nil
	}
	return strings.ToLower(strings.TrimPrefix(strings.TrimPrefix(s, "SIDE_"), "RESULT_REASON_"))
}
func replaceGameID(v interface{}, id string) interface{} {
	switch x := v.(type) {
	case string:
		if x == "{game_id}" {
			return id
		}
		return x
	case map[string]interface{}:
		for k, vv := range x {
			x[k] = replaceGameID(vv, id)
		}
	case []interface{}:
		for i, vv := range x {
			x[i] = replaceGameID(vv, id)
		}
	}
	return v
}
func matchesExpected(got, want interface{}) bool {
	switch w := want.(type) {
	case map[string]interface{}:
		g, ok := got.(map[string]interface{})
		if !ok {
			return false
		}
		for k, v := range w {
			if !matchesExpected(g[k], v) {
				return false
			}
		}
		return true
	case []interface{}:
		g, ok := got.([]interface{})
		if !ok || len(g) != len(w) {
			return false
		}
		for i, v := range w {
			if !matchesExpected(g[i], v) {
				return false
			}
		}
		return true
	default:
		return reflect.DeepEqual(got, w)
	}
}

func normalize(v interface{}) interface{} {
	b, _ := json.Marshal(v)
	var x interface{}
	_ = json.Unmarshal(b, &x)
	return x
}

func requestID(c map[string]interface{}, id, operation string) string {
	if x, ok := c["request_id"].(string); ok && x != "" {
		return x
	}
	ordinal, _ := c["_ordinal"].(float64)
	return fmt.Sprintf("%s-%s-%03d", id, operation, int(ordinal))
}
func stringValue(v interface{}, d string) string {
	if x, ok := v.(string); ok {
		return x
	}
	return d
}
func boolValue(v interface{}) bool { x, _ := v.(bool); return x }
func enumSide(s string) pb.Side {
	if strings.EqualFold(s, "gote") {
		return pb.Side_GOTE
	}
	return pb.Side_SENTE
}
func enumPiece(s string) pb.PieceType {
	v := strings.ToUpper(s)
	for k, n := range pb.PieceType_value {
		if k == v {
			return pb.PieceType(n)
		}
	}
	return pb.PieceType_PAWN
}
