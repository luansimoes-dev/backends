package com.shogi.pekko.engine;

import java.util.List;

public final class Rules {
    private Rules() {}

    public static boolean validMove(Board board, Position from, Position to, Side player, boolean promote) {
        if (!from.inside() || !to.inside()) return false;
        Piece piece = board.get(from);
        if (piece == null || piece.owner() != player) return false;
        Piece destination = board.get(to);
        if (destination != null && destination.owner() == player) return false;
        if (!pieceCanReach(board, piece, from, to)) return false;
        if (promote && (!piece.type().promotable()
            || (!board.inPromotionZone(from, player) && !board.inPromotionZone(to, player)))) return false;
        if (promote && !piece.type().promotable()) return false;
        Board.MoveResult move = board.move(from, to, promote);
        return move.error() == null && !inCheck(move.board(), player);
    }

    public static boolean validDrop(Board board, PieceType type, Position to, Side player) {
        if (!to.inside()) return false;
        if (!board.empty(to)) return false;
        if (!board.hands().get(player).contains(type)) return false;
        if (type == PieceType.PAWN) {
            for (int row = 0; row < 9; row++) {
                Piece piece = board.get(new Position(row, to.col()));
                if (piece != null && piece.owner() == player && piece.type() == PieceType.PAWN) return false;
            }
        }
        if (player == Side.SENTE) {
            if ((type == PieceType.PAWN || type == PieceType.LANCE) && to.row() == 0) return false;
            if (type == PieceType.KNIGHT && to.row() <= 1) return false;
        } else {
            if ((type == PieceType.PAWN || type == PieceType.LANCE) && to.row() == 8) return false;
            if (type == PieceType.KNIGHT && to.row() >= 7) return false;
        }
        Board dropped = board.drop(type, to, player);
        return !inCheck(dropped, player);
    }

    public static boolean inCheck(Board board, Side player) {
        Position king = board.kingPosition(player);
        if (king == null) return false;
        for (var entry : board.piecesOf(player.opponent()).toList()) {
            if (pieceCanReachAttack(board, entry.getValue(), entry.getKey(), king)) return true;
        }
        return false;
    }

    public static boolean checkmate(Board board, Side player) {
        if (!inCheck(board, player)) return false;
        for (var entry : board.piecesOf(player).toList()) {
            for (int row = 0; row < 9; row++) {
                for (int col = 0; col < 9; col++) {
                    Position to = new Position(row, col);
                    if (validMove(board, entry.getKey(), to, player, false)) return false;
                    if (entry.getValue().type().promotable()
                        && board.inPromotionZone(entry.getKey(), player)
                        || board.inPromotionZone(to, player)) {
                        if (validMove(board, entry.getKey(), to, player, true)) return false;
                    }
                }
            }
            if (legalDropsExist(board, player)) return false;
        }
        return true;
    }

    private static boolean legalDropsExist(Board board, Side player) {
        for (PieceType type : List.copyOf(board.hands().get(player))) {
            for (int row = 0; row < 9; row++) {
                for (int col = 0; col < 9; col++) {
                    if (validDrop(board, type, new Position(row, col), player)) return true;
                }
            }
        }
        return false;
    }

    private static boolean pieceCanReach(Board board, Piece piece, Position from, Position to) {
        return pieceCanReachAttack(board, piece, from, to);
    }

    private static boolean pieceCanReachAttack(Board board, Piece piece, Position from, Position to) {
        int dr = to.row() - from.row();
        int dc = to.col() - from.col();
        int ar = Math.abs(dr);
        int ac = Math.abs(dc);
        return switch (piece.type()) {
            case PAWN -> piece.owner() == Side.SENTE ? dr == -1 && dc == 0 : dr == 1 && dc == 0;
            case LANCE -> (piece.owner() == Side.SENTE ? dr < 0 && dc == 0 : dr > 0 && dc == 0)
                && clearPath(board, from, to);
            case KNIGHT -> piece.owner() == Side.SENTE ? dr == -2 && ac == 1 : dr == 2 && ac == 1;
            case SILVER -> piece.owner() == Side.SENTE
                ? (dr == -1 && ac <= 1) || (dr == 1 && ac == 1)
                : (dr == 1 && ac <= 1) || (dr == -1 && ac == 1);
            case GOLD, PROMOTED_PAWN, PROMOTED_LANCE, PROMOTED_KNIGHT, PROMOTED_SILVER ->
                goldMove(piece.owner(), dr, dc);
            case BISHOP -> ar == ac && ar > 0 && clearPath(board, from, to);
            case ROOK -> ((dr == 0 && dc != 0) || (dc == 0 && dr != 0)) && clearPath(board, from, to);
            case KING -> ar <= 1 && ac <= 1 && (ar != 0 || ac != 0);
            case PROMOTED_BISHOP -> (ar == ac && ar > 0 && clearPath(board, from, to))
                || (ar <= 1 && ac <= 1 && (ar != 0 || ac != 0));
            case PROMOTED_ROOK -> (((dr == 0 && dc != 0) || (dc == 0 && dr != 0)) && clearPath(board, from, to))
                || (ar == 1 && ac == 1);
        };
    }

    private static boolean goldMove(Side owner, int dr, int dc) {
        if (owner == Side.SENTE) {
            return (dr == -1 && dc == 0) || (dr == -1 && Math.abs(dc) == 1)
                || (dr == 0 && Math.abs(dc) == 1) || (dr == 1 && dc == 0);
        }
        return (dr == 1 && dc == 0) || (dr == 1 && Math.abs(dc) == 1)
            || (dr == 0 && Math.abs(dc) == 1) || (dr == -1 && dc == 0);
    }

    private static boolean clearPath(Board board, Position from, Position to) {
        int dr = Integer.compare(to.row(), from.row());
        int dc = Integer.compare(to.col(), from.col());
        int row = from.row() + dr;
        int col = from.col() + dc;
        while (row != to.row() || col != to.col()) {
            if (board.get(new Position(row, col)) != null) return false;
            row += dr;
            col += dc;
        }
        return true;
    }
}
