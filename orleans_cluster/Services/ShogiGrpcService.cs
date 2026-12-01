using Google.Protobuf;
using Grpc.Core;
using Orleans;
using Shogi.Benchmark.V1;

namespace Shogi.Orleans.Services;

public sealed class ShogiGrpcService(IGrainFactory grains) : ShogiService.ShogiServiceBase
{
    public override Task<GameResponse> CreateGame(CreateGameRequest request, ServerCallContext context) =>
        Execute<GameResponse>(request.GameId, "CreateGame", request.ToByteArray(), GameResponse.Parser, context);

    public override Task<GameResponse> JoinGame(JoinGameRequest request, ServerCallContext context) =>
        Execute<GameResponse>(request.Meta.GameId, "JoinGame", request.ToByteArray(), GameResponse.Parser, context);

    public override Task<GameResponse> GetState(GetStateRequest request, ServerCallContext context) =>
        Execute<GameResponse>(request.GameId, "GetState", request.ToByteArray(), GameResponse.Parser, context);

    public override Task<GameResponse> Move(MoveRequest request, ServerCallContext context) =>
        Execute<GameResponse>(request.Meta.GameId, "Move", request.ToByteArray(), GameResponse.Parser, context);

    public override Task<GameResponse> Drop(DropRequest request, ServerCallContext context) =>
        Execute<GameResponse>(request.Meta.GameId, "Drop", request.ToByteArray(), GameResponse.Parser, context);

    public override Task<GameResponse> Resign(ResignRequest request, ServerCallContext context) =>
        Execute<GameResponse>(request.Meta.GameId, "Resign", request.ToByteArray(), GameResponse.Parser, context);

    public override Task<HistoryResponse> GetHistory(GetHistoryRequest request, ServerCallContext context) =>
        Execute<HistoryResponse>(request.GameId, "GetHistory", request.ToByteArray(), HistoryResponse.Parser, context);

    public override Task<GameResponse> Reconnect(ReconnectRequest request, ServerCallContext context) =>
        Execute<GameResponse>(request.GameId, "Reconnect", request.ToByteArray(), GameResponse.Parser, context);

    public override async Task<PingResponse> Ping(PingRequest request, ServerCallContext context)
    {
        if (string.IsNullOrEmpty(request.GameId))
        {
            return new PingResponse { Available = true, CurrentVersion = 0 };
        }

        return await Execute<PingResponse>(
            request.GameId,
            "Ping",
            request.ToByteArray(),
            PingResponse.Parser,
            context);
    }

    private async Task<TResponse> Execute<TResponse>(
        string gameId,
        string operation,
        byte[] request,
        MessageParser<TResponse> parser,
        ServerCallContext context)
        where TResponse : IMessage<TResponse>
    {
        var grain = grains.GetGrain<IGameGrain>(gameId);
        var response = await grain.ExecuteAsync(operation, request).WaitAsync(context.CancellationToken);
        return parser.ParseFrom(response);
    }
}
