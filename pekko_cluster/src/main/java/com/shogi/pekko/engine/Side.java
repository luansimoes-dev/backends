package com.shogi.pekko.engine;

public enum Side {
    SENTE, GOTE;

    public Side opponent() {
        return this == SENTE ? GOTE : SENTE;
    }
}
