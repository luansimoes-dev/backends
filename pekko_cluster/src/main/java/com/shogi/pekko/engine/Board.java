package com.shogi.pekko.engine;

import java.util.ArrayList;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Stream;

public record Board(Map<Position, Piece> squares, Map<Side, List<PieceType>> hands) {
    public Board {
        squares = Map.copyOf(squares);
        EnumMap<Side, List<PieceType>> copiedHands = new EnumMap<>(Side.class);
        copiedHands.put(Side.SENTE, List.copyOf(hands.getOrDefault(Side.SENTE, List.of())));
        copiedHands.put(Side.GOTE, List.copyOf(hands.getOrDefault(Side.GOTE, List.of())));
        hands = Map.copyOf(copiedHands);
    }

    public static Board initial() {
        Map<Position, Piece> squares = new HashMap<>();
        PieceType[] back = {PieceType.LANCE, PieceType.KNIGHT, PieceType.SILVER, PieceType.GOLD,
            PieceType.KING, PieceType.GOLD, PieceType.SILVER, PieceType.KNIGHT, PieceType.LANCE};
        for (int col = 0; col < 9; col++) {
            squares.put(new Position(0, col), new Piece(back[col], Side.GOTE));
            squares.put(new Position(2, col), new Piece(PieceType.PAWN, Side.GOTE));
            squares.put(new Position(6, col), new Piece(PieceType.PAWN, Side.SENTE));
            squares.put(new Position(8, col), new Piece(back[col], Side.SENTE));
        }
        squares.put(new Position(1, 1), new Piece(PieceType.ROOK, Side.GOTE));
        squares.put(new Position(1, 7), new Piece(PieceType.BISHOP, Side.GOTE));
        squares.put(new Position(7, 1), new Piece(PieceType.BISHOP, Side.SENTE));
        squares.put(new Position(7, 7), new Piece(PieceType.ROOK, Side.SENTE));
        EnumMap<Side, List<PieceType>> hands = new EnumMap<>(Side.class);
        hands.put(Side.SENTE, List.of());
        hands.put(Side.GOTE, List.of());
        return new Board(squares, hands);
    }

    public static Board empty() {
        EnumMap<Side, List<PieceType>> hands = new EnumMap<>(Side.class);
        hands.put(Side.SENTE, List.of());
        hands.put(Side.GOTE, List.of());
        return new Board(Map.of(), hands);
    }

    public Piece get(Position position) {
        return squares.get(position);
    }

    public boolean empty(Position position) {
        return !squares.containsKey(position);
    }

    public Board withSquare(Position position, Piece piece) {
        Map<Position, Piece> next = new HashMap<>(squares);
        if (piece == null) next.remove(position);
        else next.put(position, piece);
        return new Board(next, hands);
    }

    public Board copyWithHands(Map<Side, List<PieceType>> newHands) {
        EnumMap<Side, List<PieceType>> copy = new EnumMap<>(Side.class);
        copy.put(Side.SENTE, List.copyOf(newHands.getOrDefault(Side.SENTE, List.of())));
        copy.put(Side.GOTE, List.copyOf(newHands.getOrDefault(Side.GOTE, List.of())));
        return new Board(squares, copy);
    }

    public Position kingPosition(Side owner) {
        for (var entry : squares.entrySet()) {
            if (entry.getValue().owner() == owner && entry.getValue().type() == PieceType.KING) {
                return entry.getKey();
            }
        }
        return null;
    }

    public Stream<Map.Entry<Position, Piece>> piecesOf(Side owner) {
        return squares.entrySet().stream().filter(e -> e.getValue().owner() == owner);
    }

    public boolean inPromotionZone(Position position, Side owner) {
        return owner == Side.SENTE ? position.row() <= 2 : position.row() >= 6;
    }

    public boolean mustPromote(Piece piece, Position to) {
        if (piece.owner() == Side.SENTE) {
            if ((piece.type() == PieceType.PAWN || piece.type() == PieceType.LANCE) && to.row() == 0) return true;
            if (piece.type() == PieceType.KNIGHT && to.row() <= 1) return true;
        } else {
            if ((piece.type() == PieceType.PAWN || piece.type() == PieceType.LANCE) && to.row() == 8) return true;
            if (piece.type() == PieceType.KNIGHT && to.row() >= 7) return true;
        }
        return false;
    }

    public MoveResult move(Position from, Position to, boolean promote) {
        Piece piece = squares.get(from);
        if (piece == null) return MoveResult.error("no_piece");
        if (!to.inside()) return MoveResult.error("invalid_position");
        Piece destination = squares.get(to);
        if (destination != null && destination.owner() == piece.owner()) return MoveResult.error("own_piece_on_destination");
        if (promote && (!piece.type().promotable() || (!inPromotionZone(from, piece.owner()) && !inPromotionZone(to, piece.owner())))) {
            return MoveResult.error("invalid_promotion");
        }
        Map<Position, Piece> nextSquares = new HashMap<>(squares);
        PieceType captured = destination == null ? null : destination.type().unpromoted();
        nextSquares.remove(from);
        Piece moved = promote || mustPromote(piece, to)
            ? new Piece(piece.type().promoted(), piece.owner())
            : piece;
        nextSquares.put(to, moved);
        Map<Side, List<PieceType>> nextHands = new EnumMap<>(hands);
        if (captured != null) {
            List<PieceType> list = new ArrayList<>(hands.get(piece.owner()));
            list.add(captured);
            nextHands.put(piece.owner(), List.copyOf(list));
        }
        Board next = new Board(nextSquares, nextHands);
        return MoveResult.ok(next, captured);
    }

    public Board drop(PieceType type, Position to, Side owner) {
        Map<Position, Piece> nextSquares = new HashMap<>(squares);
        nextSquares.put(to, new Piece(type, owner));
        Map<Side, List<PieceType>> nextHands = new EnumMap<>(hands);
        List<PieceType> list = new ArrayList<>(hands.get(owner));
        list.remove(type);
        nextHands.put(owner, List.copyOf(list));
        return new Board(nextSquares, nextHands);
    }

    public record MoveResult(Board board, PieceType captured, String error) {
        static MoveResult ok(Board board, PieceType captured) { return new MoveResult(board, captured, null); }
        static MoveResult error(String error) { return new MoveResult(null, null, error); }
    }
}
