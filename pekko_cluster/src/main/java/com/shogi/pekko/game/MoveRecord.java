package com.shogi.pekko.game;

import com.shogi.pekko.engine.PieceType;
import com.shogi.pekko.engine.Position;
import com.shogi.pekko.engine.Side;

public record MoveRecord(
    int moveNumber,
    String playerId,
    Side side,
    String kind,
    Position from,
    Position to,
    PieceType pieceType,
    PieceType capturedPieceType,
    boolean promoted,
    String notation,
    String requestId
) {}
