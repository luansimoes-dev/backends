ExUnit.start()

try do
  Ecto.Adapters.SQL.query!(
    Shogi.Repo,
    "TRUNCATE users_tokens, users, game_moves, game_players, games RESTART IDENTITY CASCADE",
    []
  )
rescue
  _ -> :ok
end
