using Microsoft.Extensions.Hosting;
using Microsoft.AspNetCore.Server.Kestrel.Core;
using Orleans.Configuration;
using Shogi.Orleans.Persistence;
using Shogi.Orleans.Services;

var builder = WebApplication.CreateBuilder(args);
var grpcPort = ReadPort("GRPC_PORT", 50052);
var siloPort = ReadPort("ORLEANS_SILO_PORT", 11111);
var gatewayPort = ReadPort("ORLEANS_GATEWAY_PORT", 30000);

builder.WebHost.ConfigureKestrel(options =>
    options.ListenAnyIP(grpcPort, listen => listen.Protocols = HttpProtocols.Http2));
builder.Host.UseOrleans(silo =>
{
    silo.UseLocalhostClustering(siloPort, gatewayPort);
    silo.Configure<ClusterOptions>(options =>
    {
        options.ClusterId = Environment.GetEnvironmentVariable("ORLEANS_CLUSTER_ID") ?? "shogi-orleans";
        options.ServiceId = Environment.GetEnvironmentVariable("ORLEANS_SERVICE_ID") ?? "shogi-orleans";
    });
    silo.Configure<GrainCollectionOptions>(options =>
    {
        options.CollectionAge = TimeSpan.FromMinutes(2);
    });
});

builder.Services.AddSingleton<GameRepository>();
builder.Services.AddGrpc();

var app = builder.Build();
app.MapGrpcService<ShogiGrpcService>();
app.MapGet("/", () => "Shogi Orleans gRPC backend");
await app.RunAsync();

static int ReadPort(string name, int defaultValue)
{
    var value = Environment.GetEnvironmentVariable(name);
    return value is null ? defaultValue : int.Parse(value);
}
