using System.Text.Json;
using Npgsql;

namespace Shogi.Orleans.Persistence;

public sealed record GameSnapshot(byte[] State, List<byte[]> History, Dictionary<string, byte[]> Requests);

public sealed class GameRepository
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);
    private readonly string _connectionString;

    public GameRepository()
    {
        _connectionString = ParseConnectionString(
            Environment.GetEnvironmentVariable("DATABASE_URL") ??
            "Host=127.0.0.1;Port=5432;Database=postgres;Username=postgres");
        InitializeAsync().GetAwaiter().GetResult();
    }

    public async Task<GameSnapshot?> LoadAsync(string gameId)
    {
        await using var connection = new NpgsqlConnection(_connectionString);
        await connection.OpenAsync();
        await using var command = new NpgsqlCommand(
            "SELECT snapshot_json FROM shogi_orleans_games WHERE game_id = @game_id",
            connection);
        command.Parameters.AddWithValue("game_id", gameId);
        var value = await command.ExecuteScalarAsync();
        return value is string json ? JsonSerializer.Deserialize<GameSnapshot>(json, JsonOptions) : null;
    }

    public async Task SaveAsync(string gameId, GameSnapshot snapshot)
    {
        var json = JsonSerializer.Serialize(snapshot, JsonOptions);
        await using var connection = new NpgsqlConnection(_connectionString);
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();
        await using var command = new NpgsqlCommand(
            """
            INSERT INTO shogi_orleans_games(game_id, snapshot_json)
            VALUES (@game_id, @snapshot_json::jsonb)
            ON CONFLICT (game_id) DO UPDATE SET snapshot_json = EXCLUDED.snapshot_json
            """,
            connection,
            transaction);
        command.Parameters.AddWithValue("game_id", gameId);
        command.Parameters.AddWithValue("snapshot_json", json);
        await command.ExecuteNonQueryAsync();
        await transaction.CommitAsync();
    }

    private async Task InitializeAsync()
    {
        await using var connection = new NpgsqlConnection(_connectionString);
        await connection.OpenAsync();
        await using var command = new NpgsqlCommand(
            """
            CREATE TABLE IF NOT EXISTS shogi_orleans_games (
                game_id TEXT PRIMARY KEY,
                snapshot_json JSONB NOT NULL
            )
            """,
            connection);
        await command.ExecuteNonQueryAsync();
    }

    private static string ParseConnectionString(string value)
    {
        if (!Uri.TryCreate(value, UriKind.Absolute, out var uri) ||
            (uri.Scheme != "postgres" && uri.Scheme != "postgresql"))
        {
            return value;
        }

        var builder = new NpgsqlConnectionStringBuilder
        {
            Host = uri.Host,
            Port = uri.IsDefaultPort ? 5432 : uri.Port,
            Database = uri.AbsolutePath.Trim('/'),
            Username = Uri.UnescapeDataString(uri.UserInfo.Split(':', 2)[0])
        };
        var credentials = uri.UserInfo.Split(':', 2);
        if (credentials.Length == 2)
        {
            builder.Password = Uri.UnescapeDataString(credentials[1]);
        }

        foreach (var item in uri.Query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var pair = item.Split('=', 2);
            if (pair.Length == 2 && pair[0].Equals("sslmode", StringComparison.OrdinalIgnoreCase))
            {
                builder.SslMode = Enum.Parse<Npgsql.SslMode>(Uri.UnescapeDataString(pair[1]), true);
            }
        }

        return builder.ConnectionString;
    }
}
