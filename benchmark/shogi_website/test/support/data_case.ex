defmodule Shogi.DataCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      alias Shogi.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import Shogi.DataCase
    end
  end

  setup _tags do
    truncate_tables()
    :ok
  end

  def truncate_tables do
    Ecto.Adapters.SQL.query!(
      Shogi.Repo,
      "TRUNCATE users_tokens, users, game_moves, game_players, games RESTART IDENTITY CASCADE",
      []
    )
  rescue
    _ -> :ok
  end

  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
