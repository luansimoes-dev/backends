package com.shogi.pekko.engine;

public record Position(int row, int col) {
    public boolean inside() {
        return row >= 0 && row <= 8 && col >= 0 && col <= 8;
    }
}
