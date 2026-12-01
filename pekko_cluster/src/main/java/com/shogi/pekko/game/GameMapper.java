package com.shogi.pekko.game;

import com.shogi.pekko.engine.Board;
import com.shogi.pekko.engine.Piece;
import com.shogi.pekko.engine.PieceType;
import com.shogi.pekko.engine.Position;
import com.shogi.pekko.engine.Side;
import com.shogi.pekko.engine.TimeControl;
import org.shogi.benchmark.v1.*;

import java.util.ArrayList;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

public final class GameMapper {
    private GameMapper() {}

    public static Side side(org.shogi.benchmark.v1.Side side) {
        return switch (side) {
            case SENTE -> Side.SENTE;
            case GOTE -> Side.GOTE;
            default -> null;
        };
    }

    public static org.shogi.benchmark.v1.Side protoSide(Side side) {
        if (side == null) return org.shogi.benchmark.v1.Side.SIDE_UNSPECIFIED;
        return side == Side.SENTE ? org.shogi.benchmark.v1.Side.SENTE : org.shogi.benchmark.v1.Side.GOTE;
    }

    public static org.shogi.benchmark.v1.GamePhase protoPhase(GamePhase phase) {
        if (phase == null) return org.shogi.benchmark.v1.GamePhase.GAME_PHASE_UNSPECIFIED;
        return switch (phase) {
            case WAITING -> org.shogi.benchmark.v1.GamePhase.WAITING;
            case PLAYING -> org.shogi.benchmark.v1.GamePhase.PLAYING;
            case FINISHED -> org.shogi.benchmark.v1.GamePhase.FINISHED;
        };
    }

    public static GamePhase phase(org.shogi.benchmark.v1.GamePhase phase) {
        return switch (phase) {
            case PLAYING -> GamePhase.PLAYING;
            case FINISHED -> GamePhase.FINISHED;
            default -> GamePhase.WAITING;
        };
    }

    public static ResultReason resultReason(org.shogi.benchmark.v1.ResultReason reason) {
        return switch (reason) {
            case CHECKMATE -> ResultReason.CHECKMATE;
            case RESIGNATION -> ResultReason.RESIGNATION;
            case TIMEOUT -> ResultReason.TIMEOUT;
            default -> null;
        };
    }

    public static org.shogi.benchmark.v1.ResultReason protoResultReason(ResultReason reason) {
        if (reason == null) return org.shogi.benchmark.v1.ResultReason.RESULT_REASON_UNSPECIFIED;
        return switch (reason) {
            case CHECKMATE -> org.shogi.benchmark.v1.ResultReason.CHECKMATE;
            case RESIGNATION -> org.shogi.benchmark.v1.ResultReason.RESIGNATION;
            case TIMEOUT -> org.shogi.benchmark.v1.ResultReason.TIMEOUT;
        };
    }

    public static Side nullableSide(org.shogi.benchmark.v1.Side side) {
        return side == org.shogi.benchmark.v1.Side.SIDE_UNSPECIFIED ? null : side(side);
    }

    public static PieceType pieceType(org.shogi.benchmark.v1.PieceType type) {
        return switch (type) {
            case KING -> PieceType.KING;
            case ROOK -> PieceType.ROOK;
            case BISHOP -> PieceType.BISHOP;
            case GOLD -> PieceType.GOLD;
            case SILVER -> PieceType.SILVER;
            case KNIGHT -> PieceType.KNIGHT;
            case LANCE -> PieceType.LANCE;
            case PAWN -> PieceType.PAWN;
            case PROMOTED_ROOK -> PieceType.PROMOTED_ROOK;
            case PROMOTED_BISHOP -> PieceType.PROMOTED_BISHOP;
            case PROMOTED_SILVER -> PieceType.PROMOTED_SILVER;
            case PROMOTED_KNIGHT -> PieceType.PROMOTED_KNIGHT;
            case PROMOTED_LANCE -> PieceType.PROMOTED_LANCE;
            case PROMOTED_PAWN -> PieceType.PROMOTED_PAWN;
            default -> null;
        };
    }

    public static org.shogi.benchmark.v1.PieceType protoPieceType(PieceType type) {
        if (type == null) return org.shogi.benchmark.v1.PieceType.PIECE_TYPE_UNSPECIFIED;
        return switch (type) {
            case KING -> org.shogi.benchmark.v1.PieceType.KING;
            case ROOK -> org.shogi.benchmark.v1.PieceType.ROOK;
            case BISHOP -> org.shogi.benchmark.v1.PieceType.BISHOP;
            case GOLD -> org.shogi.benchmark.v1.PieceType.GOLD;
            case SILVER -> org.shogi.benchmark.v1.PieceType.SILVER;
            case KNIGHT -> org.shogi.benchmark.v1.PieceType.KNIGHT;
            case LANCE -> org.shogi.benchmark.v1.PieceType.LANCE;
            case PAWN -> org.shogi.benchmark.v1.PieceType.PAWN;
            case PROMOTED_ROOK -> org.shogi.benchmark.v1.PieceType.PROMOTED_ROOK;
            case PROMOTED_BISHOP -> org.shogi.benchmark.v1.PieceType.PROMOTED_BISHOP;
            case PROMOTED_SILVER -> org.shogi.benchmark.v1.PieceType.PROMOTED_SILVER;
            case PROMOTED_KNIGHT -> org.shogi.benchmark.v1.PieceType.PROMOTED_KNIGHT;
            case PROMOTED_LANCE -> org.shogi.benchmark.v1.PieceType.PROMOTED_LANCE;
            case PROMOTED_PAWN -> org.shogi.benchmark.v1.PieceType.PROMOTED_PAWN;
        };
    }

    public static Board seedBoard(org.shogi.benchmark.v1.GameState seed) {
        HashMap<Position, Piece> squares = new HashMap<>();
        for (var square : seed.getBoard().getSquaresList()) {
            Side owner = side(square.getPiece().getOwner());
            PieceType type = pieceType(square.getPiece().getType());
            if (owner != null && type != null) {
                squares.put(new Position(square.getPosition().getRow(), square.getPosition().getCol()),
                    new Piece(type, owner));
            }
        }
        EnumMap<Side, List<PieceType>> hands = new EnumMap<>(Side.class);
        hands.put(Side.SENTE, List.of());
        hands.put(Side.GOTE, List.of());
        for (var hand : seed.getBoard().getHandsList()) {
            Side owner = side(hand.getOwner());
            if (owner != null) {
                List<PieceType> types = new ArrayList<>();
                for (var type : hand.getPiecesList()) types.add(pieceType(type));
                hands.put(owner, List.copyOf(types));
            }
        }
        return new Board(squares, hands);
    }

    public static Position position(org.shogi.benchmark.v1.Position position) {
        return position == null ? null : new Position(position.getRow(), position.getCol());
    }

    public static org.shogi.benchmark.v1.Position protoPosition(Position position) {
        return position == null ? org.shogi.benchmark.v1.Position.getDefaultInstance()
            : org.shogi.benchmark.v1.Position.newBuilder().setRow(position.row()).setCol(position.col()).build();
    }

    public static org.shogi.benchmark.v1.GameState protoState(GameState state) {
        org.shogi.benchmark.v1.Board.Builder board = org.shogi.benchmark.v1.Board.newBuilder();
        state.board().squares().entrySet().stream()
            .sorted(Map.Entry.comparingByKey(java.util.Comparator.comparingInt(Position::row).thenComparingInt(Position::col)))
            .forEach(entry -> board.addSquares(org.shogi.benchmark.v1.Square.newBuilder()
                .setPosition(protoPosition(entry.getKey()))
                .setPiece(org.shogi.benchmark.v1.Piece.newBuilder()
                    .setType(protoPieceType(entry.getValue().type())).setOwner(protoSide(entry.getValue().owner())).build())
                .build()));
        board.addHands(org.shogi.benchmark.v1.Hand.newBuilder().setOwner(org.shogi.benchmark.v1.Side.SENTE)
            .addAllPieces(state.board().hands().get(Side.SENTE).stream().map(GameMapper::protoPieceType).toList()).build());
        board.addHands(org.shogi.benchmark.v1.Hand.newBuilder().setOwner(org.shogi.benchmark.v1.Side.GOTE)
            .addAllPieces(state.board().hands().get(Side.GOTE).stream().map(GameMapper::protoPieceType).toList()).build());

        org.shogi.benchmark.v1.GameState.Builder out = org.shogi.benchmark.v1.GameState.newBuilder()
            .setGameId(state.gameId())
            .setVersion(state.version())
            .setPhase(protoPhase(state.phase()))
            .setTurn(protoSide(state.turn()))
            .setMoveCount(state.moveCount())
            .setBoard(board.build())
            .setTimeControl(org.shogi.benchmark.v1.TimeControl.newBuilder()
                .setId(state.timeControl().id())
                .setInitialSeconds(state.timeControl().initialSeconds())
                .setIncrementSeconds(state.timeControl().incrementSeconds()).build());
        if (state.winner() != null) out.setWinner(protoSide(state.winner()));
        if (state.resultReason() != null) out.setResultReason(protoResultReason(state.resultReason()));
        if (state.resignedBy() != null) out.setResignedBy(protoSide(state.resignedBy()));
        if (state.timedOutSide() != null) out.setTimedOutSide(protoSide(state.timedOutSide()));
        state.players().values().stream()
            .sorted((a, b) -> a.side() == Side.SENTE ? -1 : b.side() == Side.SENTE ? 1 : 0)
            .forEach(player -> out.addPlayers(org.shogi.benchmark.v1.PlayerSlot.newBuilder()
                .setSide(protoSide(player.side())).setPlayerId(player.playerId())
                .setDisplayName(player.displayName()).setIsBot(player.bot()).build()));
        out.addClocks(org.shogi.benchmark.v1.Clock.newBuilder().setSide(org.shogi.benchmark.v1.Side.SENTE)
            .setRemainingSeconds(state.clocks().get(Side.SENTE)).build());
        out.addClocks(org.shogi.benchmark.v1.Clock.newBuilder().setSide(org.shogi.benchmark.v1.Side.GOTE)
            .setRemainingSeconds(state.clocks().get(Side.GOTE)).build());
        return out.build();
    }

    public static ApiError protoError(String reason) {
        ApiErrorCode code = switch (reason) {
            case "game_not_found" -> ApiErrorCode.GAME_NOT_FOUND;
            case "game_not_started" -> ApiErrorCode.GAME_NOT_STARTED;
            case "game_finished" -> ApiErrorCode.GAME_FINISHED_ERROR;
            case "side_taken" -> ApiErrorCode.SIDE_TAKEN;
            case "already_joined" -> ApiErrorCode.ALREADY_JOINED;
            case "not_a_player" -> ApiErrorCode.NOT_A_PLAYER;
            case "not_your_turn" -> ApiErrorCode.NOT_YOUR_TURN;
            case "not_your_piece" -> ApiErrorCode.NOT_YOUR_PIECE;
            case "invalid_move" -> ApiErrorCode.INVALID_MOVE;
            case "invalid_drop" -> ApiErrorCode.INVALID_DROP;
            case "version_conflict" -> ApiErrorCode.VERSION_CONFLICT;
            case "duplicate_request" -> ApiErrorCode.DUPLICATE_REQUEST;
            case "invalid_time_control" -> ApiErrorCode.INVALID_TIME_CONTROL;
            case "invalid_argument" -> ApiErrorCode.INVALID_ARGUMENT;
            case "game_already_finished" -> ApiErrorCode.GAME_ALREADY_FINISHED;
            case "cannot_resign" -> ApiErrorCode.CANNOT_RESIGN;
            case "unavailable" -> ApiErrorCode.UNAVAILABLE;
            default -> ApiErrorCode.INTERNAL_ERROR;
        };
        return ApiError.newBuilder().setCode(code).setMessage(reason)
            .setRetryable(reason.equals("version_conflict") || reason.equals("unavailable")).build();
    }
}
