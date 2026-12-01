using System.Data.Common;
using System.Net;
using System.Net.Sockets;
using Microsoft.Extensions.Hosting;
using Microsoft.AspNetCore.Server.Kestrel.Core;
using Orleans.Configuration;
using Orleans.Hosting;
using Npgsql;
using Shogi.Orleans.Persistence;
using Shogi.Orleans.Services;

var builder = WebApplication.CreateBuilder(args);
var grpcPort = ReadPort("GRPC_PORT", 50052);
var siloPort = ReadPort("ORLEANS_SILO_PORT", 11111);
var gatewayPort = ReadPort("ORLEANS_GATEWAY_PORT", 30000);
var connectionString = GameRepository.ParseConnectionString(
    Environment.GetEnvironmentVariable("DATABASE_URL") ??
    "Host=127.0.0.1;Port=5432;Database=postgres;Username=postgres");
var siloHost = Environment.GetEnvironmentVariable("SILO_HOST") ?? Dns.GetHostName();
var advertisedAddress = (await Dns.GetHostAddressesAsync(siloHost))
    .FirstOrDefault(address =>
        address.AddressFamily == AddressFamily.InterNetwork &&
        !IPAddress.IsLoopback(address))
    ?? throw new InvalidOperationException($"No Docker IPv4 address found for SILO_HOST '{siloHost}'.");

DbProviderFactories.RegisterFactory("Npgsql", NpgsqlFactory.Instance);
await OrleansDatabaseSchema.InitializeAsync(connectionString);

builder.WebHost.ConfigureKestrel(options =>
    options.ListenAnyIP(grpcPort, listen => listen.Protocols = HttpProtocols.Http2));
builder.Host.UseOrleans(silo =>
{
    silo.UseAdoNetClustering(options =>
    {
        options.Invariant = "Npgsql";
        options.ConnectionString = connectionString;
    });
    silo.Configure<ClusterOptions>(options =>
    {
        options.ClusterId = Environment.GetEnvironmentVariable("ORLEANS_CLUSTER_ID") ?? "shogi-orleans";
        options.ServiceId = Environment.GetEnvironmentVariable("ORLEANS_SERVICE_ID") ?? "shogi-orleans";
    });
    silo.Configure<EndpointOptions>(options =>
    {
        options.AdvertisedIPAddress = advertisedAddress;
        options.SiloPort = siloPort;
        options.GatewayPort = gatewayPort;
        options.SiloListeningEndpoint = new IPEndPoint(IPAddress.Any, siloPort);
        options.GatewayListeningEndpoint = new IPEndPoint(IPAddress.Any, gatewayPort);
    });
    silo.Configure<ClusterMembershipOptions>(options =>
    {
        options.IAmAliveTablePublishTimeout = TimeSpan.FromSeconds(2);
        options.MaxJoinAttemptTime = TimeSpan.FromMinutes(2);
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
