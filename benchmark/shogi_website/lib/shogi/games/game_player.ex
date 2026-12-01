defmodule Shogi.Games.GamePlayer do
  use Ecto.Schema
  import Ecto.Changeset

  schema "game_players" do
    belongs_to(:game, Shogi.Games.GameRecord, foreign_key: :game_record_id)

    field(:player_id, :string)
    field(:user_id, :integer)
    field(:side, :string)
    field(:result, :string)
    field(:display_name, :string)
    field(:joined_at, :utc_datetime)
    field(:rating_before, :integer)
    field(:rating_after, :integer)
    field(:rating_change, :integer)
    field(:is_bot, :boolean, default: false)
    field(:bot_level, :string)

    timestamps(type: :utc_datetime)
  end

  def changeset(player, attrs) do
    player
    |> cast(attrs, [
      :game_record_id,
      :player_id,
      :user_id,
      :side,
      :result,
      :display_name,
      :joined_at,
      :rating_before,
      :rating_after,
      :rating_change,
      :is_bot,
      :bot_level
    ])
    |> validate_required([:game_record_id, :player_id, :side])
    |> validate_inclusion(:side, ["sente", "gote"])
    |> unique_constraint([:game_record_id, :side])
    |> unique_constraint([:game_record_id, :player_id])
  end
end
