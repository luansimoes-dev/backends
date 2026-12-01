defmodule Shogi.V1.ApiErrorCode do
  @moduledoc false

  use Protobuf,
    enum: true,
    full_name: "shogi.v1.ApiErrorCode",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :API_ERROR_CODE_UNSPECIFIED, 0
  field :GAME_NOT_FOUND, 1
  field :GAME_NOT_STARTED, 2
  field :GAME_FINISHED_ERROR, 3
  field :SIDE_TAKEN, 4
  field :ALREADY_JOINED, 5
  field :NOT_A_PLAYER, 6
  field :NOT_YOUR_TURN, 7
  field :NOT_YOUR_PIECE, 8
  field :INVALID_MOVE, 9
  field :INVALID_DROP, 10
  field :VERSION_CONFLICT, 11
  field :DUPLICATE_REQUEST, 12
  field :INVALID_TIME_CONTROL, 13
  field :INVALID_ARGUMENT, 14
  field :GAME_ALREADY_FINISHED, 15
  field :CANNOT_RESIGN, 16
  field :INTERNAL_ERROR, 17
  field :UNAVAILABLE, 18
end

defmodule Shogi.V1.Side do
  @moduledoc false

  use Protobuf,
    enum: true,
    full_name: "shogi.v1.Side",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :SIDE_UNSPECIFIED, 0
  field :SENTE, 1
  field :GOTE, 2
end

defmodule Shogi.V1.GamePhase do
  @moduledoc false

  use Protobuf,
    enum: true,
    full_name: "shogi.v1.GamePhase",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :GAME_PHASE_UNSPECIFIED, 0
  field :WAITING, 1
  field :PLAYING, 2
  field :FINISHED, 3
end

defmodule Shogi.V1.ResultReason do
  @moduledoc false

  use Protobuf,
    enum: true,
    full_name: "shogi.v1.ResultReason",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :RESULT_REASON_UNSPECIFIED, 0
  field :CHECKMATE, 1
  field :RESIGNATION, 2
  field :TIMEOUT, 3
end

defmodule Shogi.V1.PieceType do
  @moduledoc false

  use Protobuf,
    enum: true,
    full_name: "shogi.v1.PieceType",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :PIECE_TYPE_UNSPECIFIED, 0
  field :KING, 1
  field :ROOK, 2
  field :BISHOP, 3
  field :GOLD, 4
  field :SILVER, 5
  field :KNIGHT, 6
  field :LANCE, 7
  field :PAWN, 8
  field :PROMOTED_ROOK, 9
  field :PROMOTED_BISHOP, 10
  field :PROMOTED_SILVER, 11
  field :PROMOTED_KNIGHT, 12
  field :PROMOTED_LANCE, 13
  field :PROMOTED_PAWN, 14
end

defmodule Shogi.V1.EventType do
  @moduledoc false

  use Protobuf,
    enum: true,
    full_name: "shogi.v1.EventType",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :EVENT_TYPE_UNSPECIFIED, 0
  field :PLAYER_JOINED, 1
  field :GAME_STARTED, 2
  field :MOVE_APPLIED, 3
  field :DROP_APPLIED, 4
  field :GAME_FINISHED, 5
end

defmodule Shogi.V1.RequestMeta do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.RequestMeta",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :request_id, 1, type: :string, json_name: "requestId"
  field :game_id, 2, type: :string, json_name: "gameId"
  field :expected_version, 3, proto3_optional: true, type: :uint64, json_name: "expectedVersion"
end

defmodule Shogi.V1.CreateGameRequest do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.CreateGameRequest",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :request_id, 1, type: :string, json_name: "requestId"
  field :game_id, 2, type: :string, json_name: "gameId"
  field :time_control_id, 3, type: :string, json_name: "timeControlId"
  field :seed_state, 4, type: Shogi.V1.GameState, json_name: "seedState"
end

defmodule Shogi.V1.JoinGameRequest do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.JoinGameRequest",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :meta, 1, type: Shogi.V1.RequestMeta
  field :player_id, 2, type: :string, json_name: "playerId"
  field :side, 3, type: Shogi.V1.Side, enum: true
  field :display_name, 4, type: :string, json_name: "displayName"
end

defmodule Shogi.V1.GetStateRequest do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.GetStateRequest",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :game_id, 1, type: :string, json_name: "gameId"
end

defmodule Shogi.V1.MoveRequest do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.MoveRequest",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :meta, 1, type: Shogi.V1.RequestMeta
  field :player_id, 2, type: :string, json_name: "playerId"
  field :from, 3, type: Shogi.V1.Position
  field :to, 4, type: Shogi.V1.Position
  field :promote, 5, type: :bool
end

defmodule Shogi.V1.DropRequest do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.DropRequest",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :meta, 1, type: Shogi.V1.RequestMeta
  field :player_id, 2, type: :string, json_name: "playerId"
  field :piece_type, 3, type: Shogi.V1.PieceType, json_name: "pieceType", enum: true
  field :to, 4, type: Shogi.V1.Position
end

defmodule Shogi.V1.ResignRequest do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.ResignRequest",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :meta, 1, type: Shogi.V1.RequestMeta
  field :player_id, 2, type: :string, json_name: "playerId"
end

defmodule Shogi.V1.GetHistoryRequest do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.GetHistoryRequest",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :game_id, 1, type: :string, json_name: "gameId"
  field :from_move_number, 2, type: :uint32, json_name: "fromMoveNumber"
  field :limit, 3, type: :uint32
end

defmodule Shogi.V1.ReconnectRequest do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.ReconnectRequest",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :game_id, 1, type: :string, json_name: "gameId"
  field :player_id, 2, type: :string, json_name: "playerId"
  field :last_seen_version, 3, type: :uint64, json_name: "lastSeenVersion"
end

defmodule Shogi.V1.PingRequest do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.PingRequest",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :game_id, 1, type: :string, json_name: "gameId"
end

defmodule Shogi.V1.PingResponse do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.PingResponse",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :available, 1, type: :bool
  field :current_version, 2, type: :uint64, json_name: "currentVersion"
end

defmodule Shogi.V1.GameResponse do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.GameResponse",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :request_id, 1, type: :string, json_name: "requestId"
  field :success, 2, type: :bool
  field :state, 3, type: Shogi.V1.GameState
  field :event, 4, type: Shogi.V1.GameEvent
  field :error, 5, type: Shogi.V1.ApiError
end

defmodule Shogi.V1.HistoryResponse do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.HistoryResponse",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :game_id, 1, type: :string, json_name: "gameId"
  field :moves, 2, repeated: true, type: Shogi.V1.MoveRecord
  field :error, 3, type: Shogi.V1.ApiError
end

defmodule Shogi.V1.ApiError do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.ApiError",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :code, 1, type: Shogi.V1.ApiErrorCode, enum: true
  field :message, 2, type: :string
  field :retryable, 3, type: :bool
end

defmodule Shogi.V1.Position do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.Position",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :row, 1, type: :uint32
  field :col, 2, type: :uint32
end

defmodule Shogi.V1.Piece do
  @moduledoc false

  use Protobuf, full_name: "shogi.v1.Piece", protoc_gen_elixir_version: "0.17.1", syntax: :proto3

  field :type, 1, type: Shogi.V1.PieceType, enum: true
  field :owner, 2, type: Shogi.V1.Side, enum: true
end

defmodule Shogi.V1.Square do
  @moduledoc false

  use Protobuf, full_name: "shogi.v1.Square", protoc_gen_elixir_version: "0.17.1", syntax: :proto3

  field :position, 1, type: Shogi.V1.Position
  field :piece, 2, type: Shogi.V1.Piece
end

defmodule Shogi.V1.Hand do
  @moduledoc false

  use Protobuf, full_name: "shogi.v1.Hand", protoc_gen_elixir_version: "0.17.1", syntax: :proto3

  field :owner, 1, type: Shogi.V1.Side, enum: true
  field :pieces, 2, repeated: true, type: Shogi.V1.PieceType, enum: true
end

defmodule Shogi.V1.Board do
  @moduledoc false

  use Protobuf, full_name: "shogi.v1.Board", protoc_gen_elixir_version: "0.17.1", syntax: :proto3

  field :squares, 1, repeated: true, type: Shogi.V1.Square
  field :hands, 2, repeated: true, type: Shogi.V1.Hand
end

defmodule Shogi.V1.PlayerSlot do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.PlayerSlot",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :side, 1, type: Shogi.V1.Side, enum: true
  field :player_id, 2, type: :string, json_name: "playerId"
  field :display_name, 3, type: :string, json_name: "displayName"
  field :is_bot, 4, type: :bool, json_name: "isBot"
end

defmodule Shogi.V1.Clock do
  @moduledoc false

  use Protobuf, full_name: "shogi.v1.Clock", protoc_gen_elixir_version: "0.17.1", syntax: :proto3

  field :side, 1, type: Shogi.V1.Side, enum: true
  field :remaining_seconds, 2, type: :uint32, json_name: "remainingSeconds"
end

defmodule Shogi.V1.TimeControl do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.TimeControl",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :id, 1, type: :string
  field :initial_seconds, 2, type: :uint32, json_name: "initialSeconds"
  field :increment_seconds, 3, type: :uint32, json_name: "incrementSeconds"
end

defmodule Shogi.V1.GameState do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.GameState",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :game_id, 1, type: :string, json_name: "gameId"
  field :version, 2, type: :uint64
  field :phase, 3, type: Shogi.V1.GamePhase, enum: true
  field :turn, 4, type: Shogi.V1.Side, enum: true
  field :winner, 5, type: Shogi.V1.Side, enum: true
  field :result_reason, 6, type: Shogi.V1.ResultReason, json_name: "resultReason", enum: true
  field :resigned_by, 7, type: Shogi.V1.Side, json_name: "resignedBy", enum: true
  field :timed_out_side, 8, type: Shogi.V1.Side, json_name: "timedOutSide", enum: true
  field :move_count, 9, type: :uint32, json_name: "moveCount"
  field :board, 10, type: Shogi.V1.Board
  field :players, 11, repeated: true, type: Shogi.V1.PlayerSlot
  field :time_control, 12, type: Shogi.V1.TimeControl, json_name: "timeControl"
  field :clocks, 13, repeated: true, type: Shogi.V1.Clock
end

defmodule Shogi.V1.GameEvent do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.GameEvent",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  oneof :action, 0

  field :type, 1, type: Shogi.V1.EventType, enum: true
  field :version, 2, type: :uint64
  field :move_number, 3, type: :uint32, json_name: "moveNumber"
  field :side, 4, type: Shogi.V1.Side, enum: true
  field :move, 5, type: Shogi.V1.MoveApplied, oneof: 0
  field :drop, 6, type: Shogi.V1.DropApplied, oneof: 0
  field :finished, 7, type: Shogi.V1.GameFinished, oneof: 0
end

defmodule Shogi.V1.MoveApplied do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.MoveApplied",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :from, 1, type: Shogi.V1.Position
  field :to, 2, type: Shogi.V1.Position
  field :piece_type, 3, type: Shogi.V1.PieceType, json_name: "pieceType", enum: true

  field :captured_piece_type, 4,
    type: Shogi.V1.PieceType,
    json_name: "capturedPieceType",
    enum: true

  field :promoted, 5, type: :bool
end

defmodule Shogi.V1.DropApplied do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.DropApplied",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :piece_type, 1, type: Shogi.V1.PieceType, json_name: "pieceType", enum: true
  field :to, 2, type: Shogi.V1.Position
end

defmodule Shogi.V1.GameFinished do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.GameFinished",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :winner, 1, type: Shogi.V1.Side, enum: true
  field :reason, 2, type: Shogi.V1.ResultReason, enum: true
  field :resigned_by, 3, type: Shogi.V1.Side, json_name: "resignedBy", enum: true
  field :timed_out_side, 4, type: Shogi.V1.Side, json_name: "timedOutSide", enum: true
end

defmodule Shogi.V1.MoveRecord do
  @moduledoc false

  use Protobuf,
    full_name: "shogi.v1.MoveRecord",
    protoc_gen_elixir_version: "0.17.1",
    syntax: :proto3

  field :move_number, 1, type: :uint32, json_name: "moveNumber"
  field :player_id, 2, type: :string, json_name: "playerId"
  field :side, 3, type: Shogi.V1.Side, enum: true
  field :kind, 4, type: Shogi.V1.EventType, enum: true
  field :from, 5, type: Shogi.V1.Position
  field :to, 6, type: Shogi.V1.Position
  field :piece_type, 7, type: Shogi.V1.PieceType, json_name: "pieceType", enum: true

  field :captured_piece_type, 8,
    type: Shogi.V1.PieceType,
    json_name: "capturedPieceType",
    enum: true

  field :promoted, 9, type: :bool
  field :notation, 10, type: :string
  field :request_id, 11, type: :string, json_name: "requestId"
end

defmodule Shogi.V1.ShogiService.Service do
  @moduledoc false

  use GRPC.Service, name: "shogi.v1.ShogiService", protoc_gen_elixir_version: "0.17.1"

  rpc :CreateGame, Shogi.V1.CreateGameRequest, Shogi.V1.GameResponse

  rpc :JoinGame, Shogi.V1.JoinGameRequest, Shogi.V1.GameResponse

  rpc :GetState, Shogi.V1.GetStateRequest, Shogi.V1.GameResponse

  rpc :Move, Shogi.V1.MoveRequest, Shogi.V1.GameResponse

  rpc :Drop, Shogi.V1.DropRequest, Shogi.V1.GameResponse

  rpc :Resign, Shogi.V1.ResignRequest, Shogi.V1.GameResponse

  rpc :GetHistory, Shogi.V1.GetHistoryRequest, Shogi.V1.HistoryResponse

  rpc :Reconnect, Shogi.V1.ReconnectRequest, Shogi.V1.GameResponse

  rpc :Ping, Shogi.V1.PingRequest, Shogi.V1.PingResponse
end

defmodule Shogi.V1.ShogiService.Stub do
  @moduledoc false

  use GRPC.Stub, service: Shogi.V1.ShogiService.Service
end
