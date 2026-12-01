package com.shogi.pekko.grpc;

import com.shogi.pekko.engine.PieceType;
import com.shogi.pekko.engine.Position;
import com.shogi.pekko.engine.Side;
import com.shogi.pekko.game.GameEntity;
import com.shogi.pekko.game.GameMapper;
import com.shogi.pekko.persistence.GameRepository;
import io.grpc.stub.StreamObserver;
import org.apache.pekko.actor.typed.ActorSystem;
import org.apache.pekko.actor.typed.javadsl.AskPattern;
import org.apache.pekko.cluster.sharding.typed.javadsl.ClusterSharding;
import org.apache.pekko.cluster.sharding.typed.javadsl.EntityRef;
import org.shogi.benchmark.v1.*;

import java.time.Duration;

public final class ShogiGrpcService extends ShogiServiceGrpc.ShogiServiceImplBase {
    private final ActorSystem<?> system;
    private final ClusterSharding sharding;
    private final GameRepository repository;
    private final Duration timeout = Duration.ofSeconds(5);

    public ShogiGrpcService(ActorSystem<?> system, ClusterSharding sharding, GameRepository repository) {
        this.system = system;
        this.sharding = sharding;
        this.repository = repository;
    }

    private EntityRef<GameEntity.Command> entity(String gameId) {
        return sharding.entityRefFor(GameEntity.ENTITY_TYPE_KEY, gameId);
    }

    @Override
    public void createGame(CreateGameRequest request, StreamObserver<GameResponse> observer) {
        ask(entity(request.getGameId()), ref -> new GameEntity.Create(
                request.getRequestId(), request.getGameId(), request.getTimeControlId(),
                request.hasSeedState() ? request.getSeedState().toByteArray() : null, ref), observer);
    }

    @Override
    public void joinGame(JoinGameRequest request, StreamObserver<GameResponse> observer) {
        RequestMeta meta = request.getMeta();
        ask(entity(meta.getGameId()), ref -> new GameEntity.Join(
            meta.getRequestId(), meta.getGameId(), request.getPlayerId(),
            GameMapper.side(request.getSide()), request.getDisplayName(),
            meta.hasExpectedVersion() ? meta.getExpectedVersion() : null, ref), observer);
    }

    @Override
    public void getState(GetStateRequest request, StreamObserver<GameResponse> observer) {
        ask(entity(request.getGameId()), ref -> new GameEntity.GetState(request.getGameId(), ref), observer);
    }

    @Override
    public void move(MoveRequest request, StreamObserver<GameResponse> observer) {
        RequestMeta meta = request.getMeta();
        ask(entity(meta.getGameId()), ref -> new GameEntity.Move(
            meta.getRequestId(), meta.getGameId(), request.getPlayerId(),
            new Position(request.getFrom().getRow(), request.getFrom().getCol()),
            new Position(request.getTo().getRow(), request.getTo().getCol()),
            request.getPromote(), meta.hasExpectedVersion() ? meta.getExpectedVersion() : null, ref), observer);
    }

    @Override
    public void drop(DropRequest request, StreamObserver<GameResponse> observer) {
        RequestMeta meta = request.getMeta();
        ask(entity(meta.getGameId()), ref -> new GameEntity.Drop(
            meta.getRequestId(), meta.getGameId(), request.getPlayerId(),
            GameMapper.pieceType(request.getPieceType()),
            new Position(request.getTo().getRow(), request.getTo().getCol()),
            meta.hasExpectedVersion() ? meta.getExpectedVersion() : null, ref), observer);
    }

    @Override
    public void resign(ResignRequest request, StreamObserver<GameResponse> observer) {
        RequestMeta meta = request.getMeta();
        ask(entity(meta.getGameId()), ref -> new GameEntity.Resign(
            meta.getRequestId(), meta.getGameId(), request.getPlayerId(),
            meta.hasExpectedVersion() ? meta.getExpectedVersion() : null, ref), observer);
    }

    @Override
    public void getHistory(GetHistoryRequest request, StreamObserver<HistoryResponse> observer) {
        ask(entity(request.getGameId()), ref -> new GameEntity.GetHistory(
            request.getGameId(), request.getFromMoveNumber(), request.getLimit(), ref), observer);
    }

    @Override
    public void reconnect(ReconnectRequest request, StreamObserver<GameResponse> observer) {
        ask(entity(request.getGameId()), ref -> new GameEntity.Reconnect(
            request.getGameId(), request.getPlayerId(), request.getLastSeenVersion(), ref), observer);
    }

    @Override
    public void ping(PingRequest request, StreamObserver<PingResponse> observer) {
        if (request.getGameId().isEmpty()) {
            observer.onNext(PingResponse.newBuilder().setAvailable(true).setCurrentVersion(0).build());
            observer.onCompleted();
            return;
        }
        ask(entity(request.getGameId()), ref -> new GameEntity.Ping(request.getGameId(), ref), observer);
    }

    private <R> void ask(EntityRef<?> unused,
                         java.util.function.Function<org.apache.pekko.actor.typed.ActorRef<R>, GameEntity.Command> factory,
                         StreamObserver<R> observer) {
        org.apache.pekko.actor.typed.javadsl.ActorContext<?> context = null;
        EntityRef<GameEntity.Command> ref = (EntityRef<GameEntity.Command>) unused;
        AskPattern.ask(ref, (org.apache.pekko.actor.typed.ActorRef<R> replyTo) -> factory.apply(replyTo),
                timeout, system.scheduler())
            .whenComplete((response, error) -> {
                if (error != null) {
                    observer.onError(error);
                } else {
                    observer.onNext(response);
                    observer.onCompleted();
                }
            });
    }
}
