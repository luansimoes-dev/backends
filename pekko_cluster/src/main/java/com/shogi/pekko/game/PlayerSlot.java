package com.shogi.pekko.game;

import com.shogi.pekko.engine.Side;

public record PlayerSlot(Side side, String playerId, String displayName, boolean bot) {}
