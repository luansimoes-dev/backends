package com.shogi.pekko.engine;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

class BoardRulesTest {
    @Test
    void initialBoardHasFortyPieces() {
        Board board = Board.initial();
        assertEquals(40, board.squares().size());
        assertTrue(board.get(new Position(8, 4)).owner() == Side.SENTE);
        assertTrue(board.get(new Position(0, 4)).owner() == Side.GOTE);
    }

    @Test
    void sentePawnMovesForward() {
        Board board = Board.initial();
        assertTrue(Rules.validMove(board, new Position(6, 4), new Position(5, 4), Side.SENTE, false));
        assertFalse(Rules.validMove(board, new Position(6, 4), new Position(7, 4), Side.SENTE, false));
    }

    @Test
    void mandatoryPromotionIsApplied() {
        java.util.Map<Position, Piece> squares = new java.util.HashMap<>();
        squares.put(new Position(1, 4), new Piece(PieceType.PAWN, Side.SENTE));
        java.util.EnumMap<Side, java.util.List<PieceType>> hands = new java.util.EnumMap<>(Side.class);
        hands.put(Side.SENTE, java.util.List.of());
        hands.put(Side.GOTE, java.util.List.of());
        Board board = new Board(squares, hands);
        Board.MoveResult move = board.move(new Position(1, 4), new Position(0, 4), false);
        assertNull(move.error());
        assertEquals(PieceType.PROMOTED_PAWN, move.board().get(new Position(0, 4)).type());
    }

    @Test
    void pawnDropRequiresAFreeColumn() {
        Board board = Board.initial();
        Board withHand = board.copyWithHands(java.util.Map.of(
            Side.SENTE, java.util.List.of(PieceType.PAWN),
            Side.GOTE, java.util.List.of()));
        assertFalse(Rules.validDrop(withHand, PieceType.PAWN, new Position(4, 0), Side.SENTE));
    }
}
