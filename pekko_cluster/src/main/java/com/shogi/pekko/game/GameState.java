package com.shogi.pekko.game;

import com.shogi.pekko.engine.Board;
import com.shogi.pekko.engine.Side;
import com.shogi.pekko.engine.TimeControl;

import java.util.ArrayList;
import java.util.EnumMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

public record GameState(
    String gameId,
    long version,
    GamePhase phase,
    Side turn,
    Side winner,
    ResultReason resultReason,
    Side resignedBy,
    Side timedOutSide,
    int moveCount,
    Board board,
    Map<Side, PlayerSlot> players,
    TimeControl timeControl,
    Map<Side, Integer> clocks,
    List<MoveRecord> history
) {
    public GameState {
        players = Map.copyOf(players);
        EnumMap<Side, Integer> copiedClocks = new EnumMap<>(Side.class);
        copiedClocks.put(Side.SENTE, clocks.getOrDefault(Side.SENTE, timeControl.initialSeconds()));
        copiedClocks.put(Side.GOTE, clocks.getOrDefault(Side.GOTE, timeControl.initialSeconds()));
        clocks = Map.copyOf(copiedClocks);
        history = List.copyOf(history);
    }

    public static GameState waiting(String gameId, TimeControl timeControl) {
        EnumMap<Side, Integer> clocks = new EnumMap<>(Side.class);
        clocks.put(Side.SENTE, timeControl.initialSeconds());
        clocks.put(Side.GOTE, timeControl.initialSeconds());
        return new GameState(gameId, 0, GamePhase.WAITING, Side.SENTE, null, null, null, null,
            0, Board.initial(), Map.of(), timeControl, clocks, List.of());
    }

    public GameState withVersion(long version) {
        return new GameState(gameId, version, phase, turn, winner, resultReason, resignedBy, timedOutSide,
            moveCount, board, players, timeControl, clocks, history);
    }

    public GameState withSeed(org.shogi.benchmark.v1.GameState seed) {
        if (seed == null) return this;
        Board seedBoard = GameMapper.seedBoard(seed);
        LinkedHashMap<Side, PlayerSlot> seedPlayers = new LinkedHashMap<>();
        for (var slot : seed.getPlayersList()) {
            Side side = GameMapper.side(slot.getSide());
            if (side != null) {
                seedPlayers.put(side, new PlayerSlot(side, slot.getPlayerId(),
                    slot.getDisplayName().isEmpty() ? "Convidado" : slot.getDisplayName(), slot.getIsBot()));
            }
        }
        TimeControl tc = seed.getTimeControl().getId().isEmpty()
            ? timeControl
            : new TimeControl(seed.getTimeControl().getId(), seed.getTimeControl().getInitialSeconds(),
                seed.getTimeControl().getIncrementSeconds());
        EnumMap<Side, Integer> seedClocks = new EnumMap<>(Side.class);
        seedClocks.put(Side.SENTE, tc.initialSeconds());
        seedClocks.put(Side.GOTE, tc.initialSeconds());
        for (var clock : seed.getClocksList()) {
            Side side = GameMapper.side(clock.getSide());
            if (side != null) seedClocks.put(side, clock.getRemainingSeconds());
        }
        return new GameState(gameId, seed.getVersion(), GameMapper.phase(seed.getPhase()), GameMapper.side(seed.getTurn()),
            GameMapper.nullableSide(seed.getWinner()), GameMapper.resultReason(seed.getResultReason()),
            GameMapper.nullableSide(seed.getResignedBy()), GameMapper.nullableSide(seed.getTimedOutSide()),
            seed.getMoveCount(), seedBoard, seedPlayers, tc, seedClocks, List.of());
    }
}
