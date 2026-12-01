package com.shogi.pekko.persistence;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.shogi.pekko.engine.*;
import com.shogi.pekko.game.*;
import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import org.shogi.benchmark.v1.GameResponse;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.util.ArrayList;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

public final class GameRepository implements AutoCloseable {
    private static final Logger log = LoggerFactory.getLogger(GameRepository.class);
    private final HikariDataSource dataSource;
    private final ObjectMapper mapper = new ObjectMapper();
    private final Map<String, GameState> memoryStates = new ConcurrentHashMap<>();
    private final Map<String, Map<String, GameResponse>> memoryRequests = new ConcurrentHashMap<>();

    public record Loaded(GameState state, Map<String, GameResponse> requests) {}

    public GameRepository() {
        HikariDataSource ds = null;
        try {
            String url = System.getenv().getOrDefault("DATABASE_URL",
                "jdbc:postgresql://localhost:5432/shogi_pekko");
            HikariConfig config = new HikariConfig();
            config.setJdbcUrl(url);
            String user = System.getenv().getOrDefault("DB_USER", "postgres");
            String password = System.getenv().getOrDefault("DB_PASSWORD", "postgres");
            config.setUsername(user);
            config.setPassword(password);
            config.setMaximumPoolSize(8);
            ds = new HikariDataSource(config);
            createTables(ds);
            log.info("Connected to PostgreSQL");
        } catch (Exception e) {
            if (ds != null) ds.close();
            log.warn("PostgreSQL unavailable; using in-memory persistence fallback: {}", e.getMessage());
        }
        dataSource = ds;
    }

    private void createTables(HikariDataSource ds) throws Exception {
        try (Connection connection = ds.getConnection()) {
            try (var statement = connection.createStatement()) {
                statement.executeUpdate("CREATE TABLE IF NOT EXISTS game_states (game_id VARCHAR(255) PRIMARY KEY, state_json TEXT NOT NULL)");
                statement.executeUpdate("CREATE TABLE IF NOT EXISTS game_requests (game_id VARCHAR(255), request_id VARCHAR(255), response_bytes BYTEA NOT NULL, PRIMARY KEY(game_id, request_id))");
            }
        }
    }

    public synchronized Loaded load(String gameId) {
        if (dataSource == null) {
            GameState state = memoryStates.get(gameId);
            Map<String, GameResponse> requests = memoryRequests.getOrDefault(gameId, Map.of());
            return new Loaded(state, new HashMap<>(requests));
        }
        try (Connection connection = dataSource.getConnection()) {
            GameState state = null;
            try (PreparedStatement statement = connection.prepareStatement("SELECT state_json FROM game_states WHERE game_id = ?")) {
                statement.setString(1, gameId);
                try (ResultSet result = statement.executeQuery()) {
                    if (result.next()) state = fromJson(result.getString(1));
                }
            }
            Map<String, GameResponse> requests = new HashMap<>();
            try (PreparedStatement statement = connection.prepareStatement("SELECT request_id, response_bytes FROM game_requests WHERE game_id = ?")) {
                statement.setString(1, gameId);
                try (ResultSet result = statement.executeQuery()) {
                    while (result.next()) {
                        requests.put(result.getString("request_id"),
                            GameResponse.parseFrom(result.getBytes("response_bytes")));
                    }
                }
            }
            return new Loaded(state, requests);
        } catch (Exception e) {
            throw new IllegalStateException("Failed to load game " + gameId, e);
        }
    }

    public synchronized void save(GameState state, String requestId, GameResponse response) {
        if (dataSource == null) {
            memoryStates.put(state.gameId(), state);
            if (requestId != null && !requestId.isBlank()) {
                memoryRequests.computeIfAbsent(state.gameId(), ignored -> new HashMap<>()).put(requestId, response);
            }
            return;
        }
        try (Connection connection = dataSource.getConnection()) {
            connection.setAutoCommit(false);
            try (PreparedStatement statement = connection.prepareStatement(
                "INSERT INTO game_states(game_id,state_json) VALUES (?,?) ON CONFLICT(game_id) DO UPDATE SET state_json=EXCLUDED.state_json")) {
                statement.setString(1, state.gameId());
                statement.setString(2, toJson(state));
                statement.executeUpdate();
            }
            if (requestId != null && !requestId.isBlank()) {
                try (PreparedStatement statement = connection.prepareStatement(
                    "INSERT INTO game_requests(game_id,request_id,response_bytes) VALUES (?,?,?) ON CONFLICT(game_id,request_id) DO NOTHING")) {
                    statement.setString(1, state.gameId());
                    statement.setString(2, requestId);
                    statement.setBytes(3, response.toByteArray());
                    statement.executeUpdate();
                }
            }
            connection.commit();
        } catch (Exception e) {
            throw new IllegalStateException("Failed to persist game " + state.gameId(), e);
        }
    }

    public boolean exists(String gameId) {
        return load(gameId).state() != null;
    }

    private record JsonState(String gameId, long version, String phase, String turn, String winner, String resultReason,
                             String resignedBy, String timedOutSide, int moveCount,
                             List<JsonSquare> squares, JsonHands hands, List<JsonPlayer> players,
                             String tcId, int initialSeconds, int incrementSeconds, Map<String,Integer> clocks,
                             List<JsonMove> history) {}
    private record JsonSquare(int row, int col, String type, String owner) {}
    private record JsonHands(List<String> sente, List<String> gote) {}
    private record JsonPlayer(String side, String playerId, String displayName, boolean bot) {}
    private record JsonMove(int moveNumber, String playerId, String side, String kind, JsonPosition from,
                            JsonPosition to, String pieceType, String capturedPieceType, boolean promoted,
                            String notation, String requestId) {}
    private record JsonPosition(int row, int col) {}

    private String toJson(GameState state) throws Exception {
        List<JsonSquare> squares = new ArrayList<>();
        state.board().squares().entrySet().stream()
            .sorted(Map.Entry.comparingByKey(java.util.Comparator.comparingInt(Position::row).thenComparingInt(Position::col)))
            .forEach(entry -> squares.add(new JsonSquare(entry.getKey().row(), entry.getKey().col(),
                entry.getValue().type().name(), entry.getValue().owner().name())));
        JsonHands hands = new JsonHands(
            state.board().hands().get(Side.SENTE).stream().map(PieceType::name).toList(),
            state.board().hands().get(Side.GOTE).stream().map(PieceType::name).toList());
        List<JsonPlayer> players = state.players().values().stream()
            .map(p -> new JsonPlayer(p.side().name(), p.playerId(), p.displayName(), p.bot())).toList();
        Map<String,Integer> clocks = Map.of("SENTE", state.clocks().get(Side.SENTE), "GOTE", state.clocks().get(Side.GOTE));
        List<JsonMove> history = state.history().stream().map(record -> new JsonMove(record.moveNumber(),
            record.playerId(), record.side().name(), record.kind(),
            record.from() == null ? null : new JsonPosition(record.from().row(), record.from().col()),
            record.to() == null ? null : new JsonPosition(record.to().row(), record.to().col()),
            record.pieceType() == null ? null : record.pieceType().name(),
            record.capturedPieceType() == null ? null : record.capturedPieceType().name(),
            record.promoted(), record.notation(), record.requestId())).toList();
        JsonState json = new JsonState(state.gameId(), state.version(), state.phase().name(),
            state.turn().name(), state.winner() == null ? null : state.winner().name(),
            state.resultReason() == null ? null : state.resultReason().name(),
            state.resignedBy() == null ? null : state.resignedBy().name(),
            state.timedOutSide() == null ? null : state.timedOutSide().name(),
            state.moveCount(), squares, hands, players, state.timeControl().id(),
            state.timeControl().initialSeconds(), state.timeControl().incrementSeconds(), clocks, history);
        return mapper.writeValueAsString(json);
    }

    private GameState fromJson(String json) throws Exception {
        JsonState value = mapper.readValue(json, JsonState.class);
        HashMap<Position, Piece> squares = new HashMap<>();
        for (JsonSquare square : value.squares()) {
            squares.put(new Position(square.row(), square.col()),
                new Piece(PieceType.valueOf(square.type()), Side.valueOf(square.owner())));
        }
        EnumMap<Side, List<PieceType>> hands = new EnumMap<>(Side.class);
        hands.put(Side.SENTE, value.hands().sente().stream().map(PieceType::valueOf).toList());
        hands.put(Side.GOTE, value.hands().gote().stream().map(PieceType::valueOf).toList());
        Map<Side, PlayerSlot> players = new HashMap<>();
        for (JsonPlayer player : value.players()) {
            Side side = Side.valueOf(player.side());
            players.put(side, new PlayerSlot(side, player.playerId(), player.displayName(), player.bot()));
        }
        EnumMap<Side, Integer> clocks = new EnumMap<>(Side.class);
        clocks.put(Side.SENTE, value.clocks().getOrDefault("SENTE", value.initialSeconds()));
        clocks.put(Side.GOTE, value.clocks().getOrDefault("GOTE", value.initialSeconds()));
        List<MoveRecord> history = value.history().stream().map(record -> new MoveRecord(record.moveNumber(),
            record.playerId(), Side.valueOf(record.side()), record.kind(),
            record.from() == null ? null : new Position(record.from().row(), record.from().col()),
            record.to() == null ? null : new Position(record.to().row(), record.to().col()),
            record.pieceType() == null ? null : PieceType.valueOf(record.pieceType()),
            record.capturedPieceType() == null ? null : PieceType.valueOf(record.capturedPieceType()),
            record.promoted(), record.notation(), record.requestId())).toList();
        return new GameState(value.gameId(), value.version(), GamePhase.valueOf(value.phase()),
            Side.valueOf(value.turn()), value.winner() == null ? null : Side.valueOf(value.winner()),
            value.resultReason() == null ? null : ResultReason.valueOf(value.resultReason()),
            value.resignedBy() == null ? null : Side.valueOf(value.resignedBy()),
            value.timedOutSide() == null ? null : Side.valueOf(value.timedOutSide()),
            value.moveCount(), new Board(squares, hands), players,
            new TimeControl(value.tcId(), value.initialSeconds(), value.incrementSeconds()), clocks, history);
    }

    @Override
    public void close() {
        if (dataSource != null) dataSource.close();
    }
}
