package com.shogi.pekko;

import com.shogi.pekko.game.GameEntity;
import com.shogi.pekko.grpc.ShogiGrpcService;
import com.shogi.pekko.persistence.GameRepository;
import io.grpc.Server;
import io.grpc.ServerBuilder;
import org.apache.pekko.actor.typed.ActorSystem;
import org.apache.pekko.actor.typed.javadsl.Behaviors;
import org.apache.pekko.cluster.sharding.typed.javadsl.ClusterSharding;
import org.apache.pekko.cluster.sharding.typed.javadsl.Entity;

import java.io.IOException;

public final class Main {
    public static void main(String[] args) throws IOException, InterruptedException {
        ActorSystem<Void> system = ActorSystem.create(Behaviors.empty(), "ShogiPekko");
        GameRepository repository = new GameRepository();
        ClusterSharding sharding = ClusterSharding.get(system);
        sharding.init(Entity.of(GameEntity.ENTITY_TYPE_KEY,
            context -> GameEntity.create(context.getEntityId(), repository)));

        int grpcPort = Integer.parseInt(System.getenv().getOrDefault("GRPC_PORT", "50052"));
        Server server = ServerBuilder.forPort(grpcPort)
            .addService(new ShogiGrpcService(system, sharding, repository))
            .build()
            .start();
        Runtime.getRuntime().addShutdownHook(new Thread(() -> {
            server.shutdownNow();
            repository.close();
            system.terminate();
        }));
        server.awaitTermination();
    }
}
