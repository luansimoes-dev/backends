defmodule Shogi.Repo.Migrations.AddBotPlayers do
  use Ecto.Migration

  def change do
    alter table(:game_players) do
      add(:is_bot, :boolean, null: false, default: false)
      add(:bot_level, :string)
    end
  end
end
