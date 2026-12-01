using System.Reflection;
using Npgsql;

namespace Shogi.Orleans.Persistence;

public static class OrleansDatabaseSchema
{
    private const int SchemaVersion = 1;
    private const long SchemaLockId = 842_617_309;
    private static readonly string[] OfficialScripts =
    [
        "PostgreSQL-Main.sql",
        "PostgreSQL-Clustering.sql",
        "PostgreSQL-Clustering-3.7.0.sql",
        "PostgreSQL-Persistence.sql"
    ];

    public static async Task InitializeAsync(string connectionString)
    {
        await using var connection = new NpgsqlConnection(connectionString);
        await connection.OpenAsync();

        await using (var lockCommand = new NpgsqlCommand(
            "SELECT pg_advisory_lock(@lock_id)", connection))
        {
            lockCommand.Parameters.AddWithValue("lock_id", SchemaLockId);
            await lockCommand.ExecuteNonQueryAsync();
        }

        await using var transaction = await connection.BeginTransactionAsync();
        await using (var migrationTable = new NpgsqlCommand(
            """
            CREATE TABLE IF NOT EXISTS shogi_orleans_schema_migrations (
                version INTEGER PRIMARY KEY,
                applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
            )
            """,
            connection,
            transaction))
        {
            await migrationTable.ExecuteNonQueryAsync();
        }

        await using (var versionCommand = new NpgsqlCommand(
            "SELECT EXISTS (SELECT 1 FROM shogi_orleans_schema_migrations WHERE version = @version)",
            connection,
            transaction))
        {
            versionCommand.Parameters.AddWithValue("version", SchemaVersion);
            if ((bool)(await versionCommand.ExecuteScalarAsync() ?? false))
            {
                await transaction.CommitAsync();
                return;
            }
        }

        var assembly = Assembly.GetExecutingAssembly();
        foreach (var scriptName in OfficialScripts)
        {
            var resourceName = assembly.GetManifestResourceNames().SingleOrDefault(name =>
                name.EndsWith($".{scriptName}", StringComparison.Ordinal))
                ?? throw new InvalidOperationException($"Embedded Orleans schema script '{scriptName}' is missing.");
            await using var stream = assembly.GetManifestResourceStream(resourceName)
                ?? throw new InvalidOperationException($"Could not open Orleans schema script '{scriptName}'.");
            using var reader = new StreamReader(stream);
            var sql = await reader.ReadToEndAsync();
            await using var scriptCommand = new NpgsqlCommand(sql, connection, transaction);
            await scriptCommand.ExecuteNonQueryAsync();
        }

        await using (var gameTable = new NpgsqlCommand(
            """
            CREATE TABLE IF NOT EXISTS shogi_orleans_games (
                game_id TEXT PRIMARY KEY,
                snapshot_json JSONB NOT NULL
            )
            """,
            connection,
            transaction))
        {
            await gameTable.ExecuteNonQueryAsync();
        }

        await using (var recordVersion = new NpgsqlCommand(
            "INSERT INTO shogi_orleans_schema_migrations(version) VALUES (@version)",
            connection,
            transaction))
        {
            recordVersion.Parameters.AddWithValue("version", SchemaVersion);
            await recordVersion.ExecuteNonQueryAsync();
        }

        await transaction.CommitAsync();
    }
}
