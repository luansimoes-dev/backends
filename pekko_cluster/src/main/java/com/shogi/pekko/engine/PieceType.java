package com.shogi.pekko.engine;

public enum PieceType {
    KING, ROOK, BISHOP, GOLD, SILVER, KNIGHT, LANCE, PAWN,
    PROMOTED_ROOK, PROMOTED_BISHOP, PROMOTED_SILVER,
    PROMOTED_KNIGHT, PROMOTED_LANCE, PROMOTED_PAWN;

    public boolean promotable() {
        return switch (this) {
            case PAWN, LANCE, KNIGHT, SILVER, BISHOP, ROOK -> true;
            default -> false;
        };
    }

    public PieceType promoted() {
        return switch (this) {
            case PAWN -> PROMOTED_PAWN;
            case LANCE -> PROMOTED_LANCE;
            case KNIGHT -> PROMOTED_KNIGHT;
            case SILVER -> PROMOTED_SILVER;
            case BISHOP -> PROMOTED_BISHOP;
            case ROOK -> PROMOTED_ROOK;
            default -> this;
        };
    }

    public PieceType unpromoted() {
        return switch (this) {
            case PROMOTED_PAWN -> PAWN;
            case PROMOTED_LANCE -> LANCE;
            case PROMOTED_KNIGHT -> KNIGHT;
            case PROMOTED_SILVER -> SILVER;
            case PROMOTED_BISHOP -> BISHOP;
            case PROMOTED_ROOK -> ROOK;
            default -> this;
        };
    }
}
