package com.shogi.pekko.game;

import com.shogi.pekko.engine.*;
import com.shogi.pekko.persistence.GameRepository;
import org.apache.pekko.actor.typed.ActorRef;
import org.apache.pekko.actor.typed.Behavior;
import org.apache.pekko.actor.typed.javadsl.AbstractBehavior;
import org.apache.pekko.actor.typed.javadsl.ActorContext;
import org.apache.pekko.actor.typed.javadsl.Behaviors;
import org.apache.pekko.actor.typed.javadsl.Receive;
import org.apache.pekko.cluster.sharding.typed.javadsl.EntityTypeKey;
import org.shogi.benchmark.v1.ApiError;
import org.shogi.benchmark.v1.DropApplied;
import org.shogi.benchmark.v1.EventType;
import org.shogi.benchmark.v1.GameEvent;
import org.shogi.benchmark.v1.GameFinished;
import org.shogi.benchmark.v1.GameResponse;
import org.shogi.benchmark.v1.HistoryResponse;
import org.shogi.benchmark.v1.MoveApplied;
import org.shogi.benchmark.v1.PingResponse;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

public final class GameEntity extends AbstractBehavior<GameEntity.Command> {
    public static final EntityTypeKey<Command> ENTITY_TYPE_KEY =
        EntityTypeKey.create(Command.class, "ShogiGame");

    public sealed interface Command permits Create, Join, GetState, Move, Drop, Resign, GetHistory, Reconnect, Ping {}
    public record Create(String requestId, String gameId, String timeControlId, byte[] seedState, ActorRef<GameResponse> replyTo) implements Command {}
    public record Join(String requestId, String gameId, String playerId, Side side, String displayName, Long expectedVersion, ActorRef<GameResponse> replyTo) implements Command {}
    public record GetState(String gameId, ActorRef<GameResponse> replyTo) implements Command {}
    public record Move(String requestId, String gameId, String playerId, Position from, Position to, boolean promote, Long expectedVersion, ActorRef<GameResponse> replyTo) implements Command {}
    public record Drop(String requestId, String gameId, String playerId, PieceType pieceType, Position to, Long expectedVersion, ActorRef<GameResponse> replyTo) implements Command {}
    public record Resign(String requestId, String gameId, String playerId, Long expectedVersion, ActorRef<GameResponse> replyTo) implements Command {}
    public record GetHistory(String gameId, int from, int limit, ActorRef<HistoryResponse> replyTo) implements Command {}
    public record Reconnect(String gameId, String playerId, long lastSeenVersion, ActorRef<GameResponse> replyTo) implements Command {}
    public record Ping(String gameId, ActorRef<PingResponse> replyTo) implements Command {}

    private final String entityId;
    private final GameRepository repository;
    private GameState state;
    private final Map<String, GameResponse> requests;

    public static Behavior<Command> create(String entityId, GameRepository repository) {
        return Behaviors.setup(context -> new GameEntity(context, entityId, repository));
    }

    private GameEntity(ActorContext<Command> context, String entityId, GameRepository repository) {
        super(context);
        this.entityId = entityId;
        this.repository = repository;
        GameRepository.Loaded loaded = repository.load(entityId);
        this.state = loaded.state();
        this.requests = new HashMap<>(loaded.requests());
    }

    @Override
    public Receive<Command> createReceive() {
        return newReceiveBuilder()
            .onMessage(Create.class, this::onCreate)
            .onMessage(Join.class, this::onJoin)
            .onMessage(GetState.class, this::onGetState)
            .onMessage(Move.class, this::onMove)
            .onMessage(Drop.class, this::onDrop)
            .onMessage(Resign.class, this::onResign)
            .onMessage(GetHistory.class, this::onHistory)
            .onMessage(Reconnect.class, this::onReconnect)
            .onMessage(Ping.class, this::onPing)
            .build();
    }

    private Behavior<Command> onCreate(Create command) {
        if (cached(command.requestId(), command.replyTo)) return this;
        if (state != null) {
            replyError(command.replyTo(), command.requestId(), "invalid_argument");
            return this;
        }
        org.shogi.benchmark.v1.GameState seed = null;
        if (command.seedState() != null) {
            try {
                seed = org.shogi.benchmark.v1.GameState.parseFrom(command.seedState());
            } catch (com.google.protobuf.InvalidProtocolBufferException error) {
                replyError(command.replyTo(), command.requestId(), "invalid_argument");
                return this;
            }
        }
        TimeControl tc = TimeControl.fetchExact(command.timeControlId());
        if (tc == null) {
            replyError(command.replyTo(), command.requestId(), "invalid_time_control");
            return this;
        }
        state = seed == null
            ? GameState.waiting(entityId, tc)
            : GameState.waiting(entityId, tc).withSeed(seed);
        if (state.timeControl() == null) state = state.withVersion(state.version());
        GameResponse response = success(command.requestId(), state, null);
        commit(command.requestId(), response);
        command.replyTo().tell(response);
        return this;
    }

    private Behavior<Command> onJoin(Join command) {
        if (cached(command.requestId(), command.replyTo)) return this;
        if (state == null) {
            replyError(command.replyTo(), command.requestId(), "game_not_found");
            return this;
        }
        if (command.expectedVersion != null && command.expectedVersion != state.version()) {
            replyError(command.replyTo(), command.requestId(), "version_conflict");
            return this;
        }
        if (state.players().size() >= 2) {
            replyError(command.replyTo(), command.requestId(), "game_finished");
            return this;
        }
        if (state.players().containsKey(command.side)) {
            replyError(command.replyTo(), command.requestId(), "side_taken");
            return this;
        }
        if (state.players().values().stream().anyMatch(p -> p.playerId().equals(command.playerId))) {
            replyError(command.replyTo(), command.requestId(), "already_joined");
            return this;
        }
        Map<Side, PlayerSlot> players = new LinkedHashMap<>(state.players());
        String displayName = command.displayName == null || command.displayName.isBlank()
            ? "Convidado" : command.displayName;
        players.put(command.side, new PlayerSlot(command.side, command.playerId, displayName, false));
        GamePhase phase = players.size() == 2 ? GamePhase.PLAYING : GamePhase.WAITING;
        GameEvent event = GameEvent.newBuilder()
            .setType(players.size() == 2 ? EventType.GAME_STARTED : EventType.PLAYER_JOINED)
            .setVersion(state.version() + 1)
            .setSide(GameMapper.protoSide(command.side))
            .build();
        state = new GameState(state.gameId(), state.version() + 1, phase, state.turn(), state.winner(),
            state.resultReason(), state.resignedBy(), state.timedOutSide(), state.moveCount(),
            state.board(), players, state.timeControl(), state.clocks(), state.history());
        GameResponse response = success(command.requestId(), state, event);
        commit(command.requestId(), response);
        command.replyTo().tell(response);
        return this;
    }

    private Behavior<Command> onGetState(GetState command) {
        if (state == null) replyError(command.replyTo(), "", "game_not_found");
        else command.replyTo().tell(success("", state, null));
        return this;
    }

    private Behavior<Command> onMove(Move command) {
        if (cached(command.requestId(), command.replyTo)) return this;
        if (state == null) {
            replyError(command.replyTo(), command.requestId(), "game_not_found");
            return this;
        }
        if (state.phase() == null || state.phase() == GamePhase.FINISHED) {
            replyError(command.replyTo(), command.requestId(), "game_finished");
            return this;
        }
        if (command.expectedVersion != null && command.expectedVersion != state.version()) {
            replyError(command.replyTo(), command.requestId(), "version_conflict");
            return this;
        }
        PlayerSlot player = findPlayer(command.playerId);
        if (player == null) {
            replyError(command.replyTo(), command.requestId(), "not_a_player");
            return this;
        }
        if (player.side() != state.turn()) {
            replyError(command.replyTo(), command.requestId(), "not_your_turn");
            return this;
        }
        Piece piece = state.board().get(command.from);
        if (piece == null) {
            replyError(command.replyTo(), command.requestId(), "invalid_move");
            return this;
        }
        if (piece.owner() != player.side()) {
            replyError(command.replyTo(), command.requestId(), "not_your_piece");
            return this;
        }
        if (!Rules.validMove(state.board(), command.from, command.to, player.side(), command.promote)) {
            replyError(command.replyTo(), command.requestId(), "invalid_move");
            return this;
        }
        Board.MoveResult moved = state.board().move(command.from, command.to, command.promote);
        Side nextTurn = player.side().opponent();
        boolean checkmate = Rules.checkmate(moved.board(), nextTurn);
        int nextMoveCount = state.moveCount() + 1;
        long nextVersion = state.version() + 1;
        GamePhase nextPhase = checkmate ? GamePhase.FINISHED : state.phase();
        ResultReason reason = checkmate ? ResultReason.CHECKMATE : state.resultReason();
        Side winner = checkmate ? player.side() : state.winner();
        GameEvent event;
        if (checkmate) {
            event = GameEvent.newBuilder().setType(EventType.GAME_FINISHED).setVersion(nextVersion)
                .setMoveNumber(nextMoveCount).setSide(GameMapper.protoSide(player.side()))
                .setFinished(GameFinished.newBuilder().setWinner(GameMapper.protoSide(player.side()))
                    .setReason(org.shogi.benchmark.v1.ResultReason.CHECKMATE)
                    .setResignedBy(org.shogi.benchmark.v1.Side.SIDE_UNSPECIFIED).build()).build();
        } else {
            event = GameEvent.newBuilder().setType(EventType.MOVE_APPLIED).setVersion(nextVersion)
                .setMoveNumber(nextMoveCount).setSide(GameMapper.protoSide(player.side()))
                .setMove(MoveApplied.newBuilder().setFrom(GameMapper.protoPosition(command.from))
                    .setTo(GameMapper.protoPosition(command.to))
                    .setPieceType(GameMapper.protoPieceType(piece.type()))
                    .setCapturedPieceType(GameMapper.protoPieceType(moved.captured()))
                    .setPromoted(command.promote || state.board().mustPromote(piece, command.to)).build()).build();
        }
        MoveRecord record = new MoveRecord(nextMoveCount, command.playerId, player.side(), "MOVE_APPLIED",
            command.from, command.to, piece.type(), moved.captured(),
            command.promote || state.board().mustPromote(piece, command.to),
            command.from.row() + "," + command.from.col() + "-" + command.to.row() + "," + command.to.col(),
            command.requestId);
        List<MoveRecord> history = new ArrayList<>(state.history());
        history.add(record);
        state = new GameState(state.gameId(), nextVersion, nextPhase, nextTurn, winner, reason,
            state.resignedBy(), state.timedOutSide(), nextMoveCount, moved.board(), state.players(),
            state.timeControl(), state.clocks(), history);
        GameResponse response = success(command.requestId(), state, event);
        commit(command.requestId(), response);
        command.replyTo().tell(response);
        return this;
    }

    private Behavior<Command> onDrop(Drop command) {
        if (cached(command.requestId(), command.replyTo)) return this;
        if (state == null) {
            replyError(command.replyTo(), command.requestId(), "game_not_found");
            return this;
        }
        if (state.phase() == GamePhase.FINISHED) {
            replyError(command.replyTo(), command.requestId(), "game_finished");
            return this;
        }
        if (command.expectedVersion != null && command.expectedVersion != state.version()) {
            replyError(command.replyTo(), command.requestId(), "version_conflict");
            return this;
        }
        PlayerSlot player = findPlayer(command.playerId);
        if (player == null) {
            replyError(command.replyTo(), command.requestId(), "not_a_player");
            return this;
        }
        if (player.side() != state.turn()) {
            replyError(command.replyTo(), command.requestId(), "not_your_turn");
            return this;
        }
        if (!Rules.validDrop(state.board(), command.pieceType, command.to, player.side())) {
            replyError(command.replyTo(), command.requestId(), "invalid_drop");
            return this;
        }
        Board dropped = state.board().drop(command.pieceType, command.to, player.side());
        int nextMoveCount = state.moveCount() + 1;
        long nextVersion = state.version() + 1;
        GameEvent event = GameEvent.newBuilder().setType(EventType.DROP_APPLIED).setVersion(nextVersion)
            .setMoveNumber(nextMoveCount).setSide(GameMapper.protoSide(player.side()))
            .setDrop(DropApplied.newBuilder().setPieceType(GameMapper.protoPieceType(command.pieceType))
                .setTo(GameMapper.protoPosition(command.to)).build()).build();
        MoveRecord record = new MoveRecord(nextMoveCount, command.playerId, player.side(), "DROP_APPLIED",
            null, command.to, command.pieceType, null, false, "", command.requestId);
        List<MoveRecord> history = new ArrayList<>(state.history());
        history.add(record);
        state = new GameState(state.gameId(), nextVersion, state.phase(), player.side().opponent(),
            state.winner(), state.resultReason(), state.resignedBy(), state.timedOutSide(),
            nextMoveCount, dropped, state.players(), state.timeControl(), state.clocks(), history);
        GameResponse response = success(command.requestId(), state, event);
        commit(command.requestId(), response);
        command.replyTo().tell(response);
        return this;
    }

    private Behavior<Command> onResign(Resign command) {
        if (cached(command.requestId(), command.replyTo)) return this;
        if (state == null) {
            replyError(command.replyTo(), command.requestId(), "game_not_found");
            return this;
        }
        if (state.phase() == GamePhase.FINISHED) {
            replyError(command.replyTo(), command.requestId(), "game_finished");
            return this;
        }
        if (command.expectedVersion != null && command.expectedVersion != state.version()) {
            replyError(command.replyTo(), command.requestId(), "version_conflict");
            return this;
        }
        PlayerSlot player = findPlayer(command.playerId);
        if (player == null) {
            replyError(command.replyTo(), command.requestId(), "not_a_player");
            return this;
        }
        if (state.phase() != GamePhase.PLAYING) {
            replyError(command.replyTo(), command.requestId(), "cannot_resign");
            return this;
        }
        long nextVersion = state.version() + 1;
        int nextMoveCount = state.moveCount() + 1;
        Side winner = player.side().opponent();
        state = new GameState(state.gameId(), nextVersion, GamePhase.FINISHED, state.turn(), winner,
            ResultReason.RESIGNATION, player.side(), null, nextMoveCount, state.board(), state.players(),
            state.timeControl(), state.clocks(), state.history());
        GameEvent event = GameEvent.newBuilder().setType(EventType.GAME_FINISHED).setVersion(nextVersion)
            .setMoveNumber(nextMoveCount).setSide(GameMapper.protoSide(player.side()))
            .setFinished(GameFinished.newBuilder().setWinner(GameMapper.protoSide(winner))
                .setReason(org.shogi.benchmark.v1.ResultReason.RESIGNATION)
                .setResignedBy(GameMapper.protoSide(player.side())).build()).build();
        GameResponse response = success(command.requestId(), state, event);
        commit(command.requestId(), response);
        command.replyTo().tell(response);
        return this;
    }

    private Behavior<Command> onHistory(GetHistory command) {
        if (state == null) {
            command.replyTo().tell(HistoryResponse.newBuilder().setGameId(command.gameId)
                .setError(GameMapper.protoError("game_not_found")).build());
            return this;
        }
        int start = Math.max(command.from - 1, 0);
        int limit = command.limit == 0 ? 1000 : command.limit;
        List<MoveRecord> selected = state.history().stream().skip(start).limit(limit).toList();
        HistoryResponse.Builder out = HistoryResponse.newBuilder().setGameId(command.gameId);
        for (MoveRecord record : selected) {
            org.shogi.benchmark.v1.MoveRecord.Builder builder = org.shogi.benchmark.v1.MoveRecord.newBuilder()
                .setMoveNumber(record.moveNumber()).setPlayerId(record.playerId())
                .setSide(GameMapper.protoSide(record.side()))
                .setKind(record.kind().equals("DROP_APPLIED") ? EventType.DROP_APPLIED : EventType.MOVE_APPLIED)
                .setPieceType(GameMapper.protoPieceType(record.pieceType()))
                .setCapturedPieceType(GameMapper.protoPieceType(record.capturedPieceType()))
                .setPromoted(record.promoted()).setNotation(record.notation()).setRequestId(record.requestId());
            if (record.from() != null) builder.setFrom(GameMapper.protoPosition(record.from()));
            if (record.to() != null) builder.setTo(GameMapper.protoPosition(record.to()));
            out.addMoves(builder.build());
        }
        command.replyTo().tell(out.build());
        return this;
    }

    private Behavior<Command> onReconnect(Reconnect command) {
        if (state == null) replyError(command.replyTo(), "", "game_not_found");
        else command.replyTo().tell(success("", state, null));
        return this;
    }

    private Behavior<Command> onPing(Ping command) {
        command.replyTo().tell(PingResponse.newBuilder().setAvailable(state != null)
            .setCurrentVersion(state == null ? 0 : state.version()).build());
        return this;
    }

    private PlayerSlot findPlayer(String playerId) {
        if (state == null) return null;
        return state.players().values().stream().filter(p -> p.playerId().equals(playerId)).findFirst().orElse(null);
    }

    private boolean cached(String requestId, ActorRef<GameResponse> replyTo) {
        if (requestId == null || requestId.isBlank()) return false;
        GameResponse response = requests.get(requestId);
        if (response == null) return false;
        replyTo.tell(response);
        return true;
    }

    private void commit(String requestId, GameResponse response) {
        try {
            repository.save(state, requestId, response);
            if (requestId != null && !requestId.isBlank()) requests.put(requestId, response);
        } catch (RuntimeException exception) {
            throw exception;
        }
    }

    private static GameResponse success(String requestId, GameState state, GameEvent event) {
        GameResponse.Builder out = GameResponse.newBuilder().setRequestId(requestId == null ? "" : requestId)
            .setSuccess(true).setState(GameMapper.protoState(state));
        if (event != null) out.setEvent(event);
        return out.build();
    }

    private static void replyError(ActorRef<GameResponse> replyTo, String requestId, String reason) {
        replyTo.tell(GameResponse.newBuilder().setRequestId(requestId == null ? "" : requestId)
            .setSuccess(false).setError(GameMapper.protoError(reason)).build());
    }
}
