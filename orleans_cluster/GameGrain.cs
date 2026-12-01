using System.Globalization;
using Google.Protobuf;
using Orleans;
using Shogi.Orleans.Persistence;
using Shogi.Benchmark.V1;
using ProtoGamePhase = Shogi.Benchmark.V1.GamePhase;
using ProtoPieceType = Shogi.Benchmark.V1.PieceType;
using ProtoResultReason = Shogi.Benchmark.V1.ResultReason;
using ProtoSide = Shogi.Benchmark.V1.Side;

namespace Shogi.Orleans;

public interface IGameGrain : IGrainWithStringKey
{
    Task<byte[]> ExecuteAsync(string operation, byte[] request);
}

public sealed class GameGrain(GameRepository repository) : Grain, IGameGrain
{
    private GameState? _state;
    private List<MoveRecord> _history = [];
    private Dictionary<string, GameResponse> _requests = new(StringComparer.Ordinal);

    public override async Task OnActivateAsync(CancellationToken cancellationToken)
    {
        var snapshot = await repository.LoadAsync(this.GetPrimaryKeyString());
        if (snapshot is not null)
        {
            _state = GameState.Parser.ParseFrom(snapshot.State);
            _history = snapshot.History.Select(MoveRecord.Parser.ParseFrom).ToList();
            _requests = snapshot.Requests.ToDictionary(
                pair => pair.Key,
                pair => GameResponse.Parser.ParseFrom(pair.Value),
                StringComparer.Ordinal);
        }

        await base.OnActivateAsync(cancellationToken);
    }

    public async Task<byte[]> ExecuteAsync(string operation, byte[] request)
    {
        var gameId = this.GetPrimaryKeyString();
        return operation switch
        {
            "CreateGame" => await CreateGameAsync(gameId, CreateGameRequest.Parser.ParseFrom(request)),
            "JoinGame" => await JoinGameAsync(gameId, JoinGameRequest.Parser.ParseFrom(request)),
            "GetState" => StateResponse(gameId),
            "Move" => await MoveAsync(gameId, MoveRequest.Parser.ParseFrom(request)),
            "Drop" => await DropAsync(gameId, DropRequest.Parser.ParseFrom(request)),
            "Resign" => await ResignAsync(gameId, ResignRequest.Parser.ParseFrom(request)),
            "GetHistory" => HistoryResponseFor(gameId, GetHistoryRequest.Parser.ParseFrom(request)),
            "Reconnect" => StateResponse(gameId),
            "Ping" => PingResponseFor(gameId),
            _ => ErrorResponse("", "invalid_argument").ToByteArray()
        };
    }

    private async Task<byte[]> CreateGameAsync(string gameId, CreateGameRequest request)
    {
        if (TryCached(request.RequestId, out var cached))
        {
            return cached;
        }

        if (_state is not null)
        {
            return ErrorResponse(request.RequestId, "invalid_argument").ToByteArray();
        }

        if (!TryTimeControl(request.TimeControlId, out var timeControl))
        {
            return ErrorResponse(request.RequestId, "invalid_time_control").ToByteArray();
        }

        var state = request.SeedState is not null
            ? SeedState(gameId, request.SeedState, timeControl)
            : NewGameState(gameId, timeControl);
        var response = Success(request.RequestId, state);
        await CommitAsync(gameId, state, [], request.RequestId, response);
        return response.ToByteArray();
    }

    private async Task<byte[]> JoinGameAsync(string gameId, JoinGameRequest request)
    {
        var meta = request.Meta;
        if (TryCached(meta.RequestId, out var cached)) return cached;
        if (_state is null) return ErrorResponse(meta.RequestId, "game_not_found").ToByteArray();
        if (HasVersionConflict(meta)) return ErrorResponse(meta.RequestId, "version_conflict").ToByteArray();
        if (_state.Players.Count >= 2) return ErrorResponse(meta.RequestId, "game_finished").ToByteArray();
        if (!ShogiBoard.TrySide(request.Side, out var side))
            return ErrorResponse(meta.RequestId, "invalid_argument").ToByteArray();
        if (_state.Players.Any(player => player.Side == request.Side))
            return ErrorResponse(meta.RequestId, "side_taken").ToByteArray();
        if (_state.Players.Any(player => player.PlayerId == request.PlayerId))
            return ErrorResponse(meta.RequestId, "already_joined").ToByteArray();

        var state = _state.Clone();
        state.Players.Add(new PlayerSlot
        {
            Side = request.Side,
            PlayerId = request.PlayerId,
            DisplayName = string.IsNullOrWhiteSpace(request.DisplayName) ? "Convidado" : request.DisplayName,
            IsBot = false
        });
        state.Phase = state.Players.Count == 2 ? ProtoGamePhase.Playing : ProtoGamePhase.Waiting;
        state.Version++;
        var eventType = state.Players.Count == 2 ? EventType.GameStarted : EventType.PlayerJoined;
        var gameEvent = new GameEvent
        {
            Type = eventType,
            Version = state.Version,
            Side = ShogiBoard.ToProto(side)
        };
        var response = Success("", state, gameEvent);
        await CommitAsync(gameId, state, _history, meta.RequestId, response);
        return response.ToByteArray();
    }

    private async Task<byte[]> MoveAsync(string gameId, MoveRequest request)
    {
        var meta = request.Meta;
        if (TryCached(meta.RequestId, out var cached)) return cached;
        if (_state is null) return ErrorResponse(meta.RequestId, "game_not_found").ToByteArray();
        if (_state.Phase == ProtoGamePhase.Finished)
            return ErrorResponse(meta.RequestId, "game_finished").ToByteArray();
        if (HasVersionConflict(meta)) return ErrorResponse(meta.RequestId, "version_conflict").ToByteArray();
        if (_state.Phase != ProtoGamePhase.Playing)
            return ErrorResponse(meta.RequestId, "game_not_started").ToByteArray();
        if (!TryPlayer(request.PlayerId, out var player))
            return ErrorResponse(meta.RequestId, "not_a_player").ToByteArray();
        if (player.Side != _state.Turn)
            return ErrorResponse(meta.RequestId, "not_your_turn").ToByteArray();

        var from = PositionFrom(request.From);
        var to = PositionFrom(request.To);
        var board = ShogiBoard.FromProto(_state.Board);
        var piece = board.Get(from);
        if (piece is null)
            return ErrorResponse(meta.RequestId, "invalid_move").ToByteArray();
        if (!Rules.ValidMove(board, from, to, SideFor(player.Side), request.Promote))
            return ErrorResponse(meta.RequestId, "invalid_move").ToByteArray();

        var nextBoard = board.Move(from, to, request.Promote, out var captured);
        var side = SideFor(player.Side);
        var nextTurn = ShogiBoard.Opponent(side);
        var nextMoveCount = _state.MoveCount + 1;
        var nextVersion = _state.Version + 1;
        var promoted = request.Promote || board.MustPromote(piece, to);
        var isCheckmate = Rules.Checkmate(nextBoard, nextTurn);
        var state = _state.Clone();
        state.Version = nextVersion;
        state.Turn = ShogiBoard.ToProto(nextTurn);
        state.MoveCount = nextMoveCount;
        state.Phase = isCheckmate ? ProtoGamePhase.Finished : _state.Phase;
        state.Winner = isCheckmate ? player.Side : _state.Winner;
        state.ResultReason = isCheckmate ? ProtoResultReason.Checkmate : _state.ResultReason;
        state.Board = nextBoard.ToProto();

        GameEvent gameEvent;
        if (isCheckmate)
        {
            gameEvent = new GameEvent
            {
                Type = EventType.GameFinished,
                Version = nextVersion,
                MoveNumber = nextMoveCount,
                Side = player.Side,
                Finished = new GameFinished
                {
                    Winner = player.Side,
                    Reason = ProtoResultReason.Checkmate,
                    ResignedBy = ProtoSide.Unspecified,
                    TimedOutSide = ProtoSide.Unspecified
                }
            };
        }
        else
        {
            gameEvent = new GameEvent
            {
                Type = EventType.MoveApplied,
                Version = nextVersion,
                MoveNumber = nextMoveCount,
                Side = player.Side,
                Move = new MoveApplied
                {
                    From = request.From.Clone(),
                    To = request.To.Clone(),
                    PieceType = ShogiBoard.ToProto(piece.Type),
                    CapturedPieceType = captured.HasValue
                        ? ShogiBoard.ToProto(captured.Value)
                        : ProtoPieceType.Unspecified,
                    Promoted = promoted
                }
            };
        }

        var history = _history.ToList();
        history.Add(new MoveRecord
        {
            MoveNumber = nextMoveCount,
            PlayerId = request.PlayerId,
            Side = player.Side,
            Kind = EventType.MoveApplied,
            From = request.From.Clone(),
            To = request.To.Clone(),
            PieceType = ShogiBoard.ToProto(piece.Type),
            CapturedPieceType = captured.HasValue
                ? ShogiBoard.ToProto(captured.Value)
                : ProtoPieceType.Unspecified,
            Promoted = promoted,
            Notation = string.Create(CultureInfo.InvariantCulture, $"{from.Row},{from.Col}-{to.Row},{to.Col}"),
            RequestId = meta.RequestId
        });
        var response = Success("", state, gameEvent);
        await CommitAsync(gameId, state, history, meta.RequestId, response);
        return response.ToByteArray();
    }

    private async Task<byte[]> DropAsync(string gameId, DropRequest request)
    {
        var meta = request.Meta;
        if (TryCached(meta.RequestId, out var cached)) return cached;
        if (_state is null) return ErrorResponse(meta.RequestId, "game_not_found").ToByteArray();
        if (_state.Phase == ProtoGamePhase.Finished)
            return ErrorResponse(meta.RequestId, "game_finished").ToByteArray();
        if (HasVersionConflict(meta)) return ErrorResponse(meta.RequestId, "version_conflict").ToByteArray();
        if (_state.Phase != ProtoGamePhase.Playing)
            return ErrorResponse(meta.RequestId, "game_not_started").ToByteArray();
        if (!TryPlayer(request.PlayerId, out var player))
            return ErrorResponse(meta.RequestId, "not_a_player").ToByteArray();
        if (player.Side != _state.Turn)
            return ErrorResponse(meta.RequestId, "not_your_turn").ToByteArray();
        if (!ShogiBoard.TryPieceType(request.PieceType, out var type))
            return ErrorResponse(meta.RequestId, "invalid_drop").ToByteArray();

        var to = PositionFrom(request.To);
        var side = SideFor(player.Side);
        var board = ShogiBoard.FromProto(_state.Board);
        if (!Rules.ValidDrop(board, type, to, side))
            return ErrorResponse(meta.RequestId, "invalid_drop").ToByteArray();

        var nextBoard = board.Drop(type, to, side);
        var nextMoveCount = _state.MoveCount + 1;
        var state = _state.Clone();
        state.Version++;
        state.MoveCount = nextMoveCount;
        state.Turn = ShogiBoard.ToProto(ShogiBoard.Opponent(side));
        state.Board = nextBoard.ToProto();
        var gameEvent = new GameEvent
        {
            Type = EventType.DropApplied,
            Version = state.Version,
            MoveNumber = nextMoveCount,
            Side = player.Side,
            Drop = new DropApplied
            {
                PieceType = ShogiBoard.ToProto(type),
                To = request.To.Clone()
            }
        };
        var history = _history.ToList();
        history.Add(new MoveRecord
        {
            MoveNumber = nextMoveCount,
            PlayerId = request.PlayerId,
            Side = player.Side,
            Kind = EventType.DropApplied,
            To = request.To.Clone(),
            PieceType = ShogiBoard.ToProto(type),
            RequestId = meta.RequestId
        });
        var response = Success("", state, gameEvent);
        await CommitAsync(gameId, state, history, meta.RequestId, response);
        return response.ToByteArray();
    }

    private async Task<byte[]> ResignAsync(string gameId, ResignRequest request)
    {
        var meta = request.Meta;
        if (TryCached(meta.RequestId, out var cached)) return cached;
        if (_state is null) return ErrorResponse(meta.RequestId, "game_not_found").ToByteArray();
        if (_state.Phase == ProtoGamePhase.Finished)
            return ErrorResponse(meta.RequestId, "game_finished").ToByteArray();
        if (HasVersionConflict(meta)) return ErrorResponse(meta.RequestId, "version_conflict").ToByteArray();
        if (!TryPlayer(request.PlayerId, out var player))
            return ErrorResponse(meta.RequestId, "not_a_player").ToByteArray();
        if (_state.Phase != ProtoGamePhase.Playing)
            return ErrorResponse(meta.RequestId, "cannot_resign").ToByteArray();

        var side = SideFor(player.Side);
        var winner = ShogiBoard.Opponent(side);
        var state = _state.Clone();
        state.Version++;
        state.Phase = ProtoGamePhase.Finished;
        state.Winner = ShogiBoard.ToProto(winner);
        state.ResultReason = ProtoResultReason.Resignation;
        state.ResignedBy = player.Side;
        state.MoveCount++;
        var gameEvent = new GameEvent
        {
            Type = EventType.GameFinished,
            Version = state.Version,
            MoveNumber = state.MoveCount,
            Side = player.Side,
            Finished = new GameFinished
            {
                Winner = ShogiBoard.ToProto(winner),
                Reason = ProtoResultReason.Resignation,
                ResignedBy = player.Side,
                TimedOutSide = ProtoSide.Unspecified
            }
        };
        var response = Success("", state, gameEvent);
        await CommitAsync(gameId, state, _history, meta.RequestId, response);
        return response.ToByteArray();
    }

    private byte[] StateResponse(string gameId) =>
        _state is null
            ? ErrorResponse("", "game_not_found").ToByteArray()
            : Success("", _state).ToByteArray();

    private byte[] HistoryResponseFor(string gameId, GetHistoryRequest request)
    {
        if (_state is null)
        {
            return new HistoryResponse
            {
                GameId = gameId,
                Error = MapError("game_not_found")
            }.ToByteArray();
        }

        var start = Math.Max((long)request.FromMoveNumber - 1, 0);
        var limit = request.Limit == 0 ? 1000 : request.Limit;
        return new HistoryResponse
        {
            GameId = gameId,
            Moves = { _history.Skip((int)Math.Min(start, int.MaxValue)).Take((int)Math.Min(limit, int.MaxValue)) }
        }.ToByteArray();
    }

    private byte[] PingResponseFor(string gameId) => new PingResponse
    {
        Available = gameId.Length == 0 || _state is not null,
        CurrentVersion = gameId.Length == 0 || _state is null ? 0 : _state.Version
    }.ToByteArray();

    private bool TryCached(string requestId, out byte[] response)
    {
        if (!string.IsNullOrWhiteSpace(requestId) && _requests.TryGetValue(requestId, out var cached))
        {
            response = cached.ToByteArray();
            return true;
        }

        response = [];
        return false;
    }

    private bool HasVersionConflict(RequestMeta meta) =>
        meta.HasExpectedVersion && meta.ExpectedVersion != _state!.Version;

    private bool TryPlayer(string playerId, out PlayerSlot player)
    {
        player = _state!.Players.FirstOrDefault(slot => slot.PlayerId == playerId)!;
        return player is not null;
    }

    private async Task CommitAsync(
        string gameId,
        GameState state,
        List<MoveRecord> history,
        string requestId,
        GameResponse response)
    {
        var requests = _requests.ToDictionary(
            pair => pair.Key,
            pair => pair.Value.ToByteArray(),
            StringComparer.Ordinal);
        if (!string.IsNullOrWhiteSpace(requestId))
        {
            requests[requestId] = response.ToByteArray();
        }

        var snapshot = new GameSnapshot(
            state.ToByteArray(),
            history.Select(move => move.ToByteArray()).ToList(),
            requests);
        await repository.SaveAsync(gameId, snapshot);

        _state = state;
        _history = history;
        _requests = requests.ToDictionary(
            pair => pair.Key,
            pair => GameResponse.Parser.ParseFrom(pair.Value),
            StringComparer.Ordinal);
    }

    private static GameState NewGameState(string gameId, TimeControl timeControl) => new()
    {
        GameId = gameId,
        Version = 0,
        Phase = ProtoGamePhase.Waiting,
        Turn = ProtoSide.Sente,
        Board = ShogiBoard.Initial().ToProto(),
        TimeControl = timeControl,
        Clocks =
        {
            new Clock { Side = ProtoSide.Sente, RemainingSeconds = timeControl.InitialSeconds },
            new Clock { Side = ProtoSide.Gote, RemainingSeconds = timeControl.InitialSeconds }
        }
    };

    private static GameState SeedState(string gameId, GameState seed, TimeControl requestedTimeControl)
    {
        var state = new GameState
        {
            GameId = gameId,
            Version = seed.Version,
            Phase = seed.Phase,
            Turn = seed.Turn is ProtoSide.Sente or ProtoSide.Gote ? seed.Turn : ProtoSide.Sente,
            Winner = seed.Winner,
            ResultReason = seed.ResultReason,
            ResignedBy = seed.ResignedBy,
            TimedOutSide = seed.TimedOutSide,
            MoveCount = seed.MoveCount,
            TimeControl = requestedTimeControl
        };
        state.Board = ShogiBoard.FromProto(seed.Board).ToProto();
        state.Players.Add(seed.Players.Select(player => new PlayerSlot
        {
            Side = player.Side,
            PlayerId = player.PlayerId,
            DisplayName = string.IsNullOrEmpty(player.DisplayName) ? "Convidado" : player.DisplayName,
            IsBot = player.IsBot
        }));
        foreach (var side in new[] { ProtoSide.Sente, ProtoSide.Gote })
        {
            var clock = seed.Clocks.FirstOrDefault(value => value.Side == side);
            state.Clocks.Add(new Clock
            {
                Side = side,
                RemainingSeconds = clock?.RemainingSeconds ?? requestedTimeControl.InitialSeconds
            });
        }

        return state;
    }

    private static bool TryTimeControl(string id, out TimeControl timeControl)
    {
        timeControl = id switch
        {
            "3_0" => new TimeControl { Id = "3_0", InitialSeconds = 180, IncrementSeconds = 0 },
            "5_0" => new TimeControl { Id = "5_0", InitialSeconds = 300, IncrementSeconds = 0 },
            "10_2" => new TimeControl { Id = "10_2", InitialSeconds = 600, IncrementSeconds = 2 },
            "15_10" => new TimeControl { Id = "15_10", InitialSeconds = 900, IncrementSeconds = 10 },
            _ => new TimeControl()
        };
        return timeControl.Id.Length > 0;
    }

    private static Side SideFor(ProtoSide side) => side == ProtoSide.Sente ? Side.Sente : Side.Gote;

    private static Position PositionFrom(Shogi.Benchmark.V1.Position? position) =>
        position is null
            ? new Position(-1, -1)
            : new Position(
                position.Row <= 8 ? (int)position.Row : -1,
                position.Col <= 8 ? (int)position.Col : -1);

    private static GameResponse Success(string requestId, GameState state, GameEvent? gameEvent = null)
    {
        var response = new GameResponse
        {
            RequestId = requestId,
            Success = true,
            State = state
        };
        if (gameEvent is not null)
        {
            response.Event = gameEvent;
        }

        return response;
    }

    private static GameResponse ErrorResponse(string requestId, string reason) => new()
    {
        RequestId = requestId,
        Success = false,
        Error = MapError(reason)
    };

    private static ApiError MapError(string reason)
    {
        var code = reason switch
        {
            "game_not_found" => ApiErrorCode.GameNotFound,
            "game_not_started" => ApiErrorCode.GameNotStarted,
            "game_finished" => ApiErrorCode.GameFinishedError,
            "side_taken" => ApiErrorCode.SideTaken,
            "already_joined" => ApiErrorCode.AlreadyJoined,
            "not_a_player" => ApiErrorCode.NotAPlayer,
            "not_your_turn" => ApiErrorCode.NotYourTurn,
            "not_your_piece" => ApiErrorCode.NotYourPiece,
            "invalid_move" => ApiErrorCode.InvalidMove,
            "invalid_drop" => ApiErrorCode.InvalidDrop,
            "version_conflict" => ApiErrorCode.VersionConflict,
            "duplicate_request" => ApiErrorCode.DuplicateRequest,
            "invalid_time_control" => ApiErrorCode.InvalidTimeControl,
            "invalid_argument" => ApiErrorCode.InvalidArgument,
            "game_already_finished" => ApiErrorCode.GameAlreadyFinished,
            "cannot_resign" => ApiErrorCode.CannotResign,
            "unavailable" => ApiErrorCode.Unavailable,
            _ => ApiErrorCode.InternalError
        };
        return new ApiError
        {
            Code = code,
            Message = reason,
            Retryable = reason is "version_conflict" or "unavailable"
        };
    }
}
