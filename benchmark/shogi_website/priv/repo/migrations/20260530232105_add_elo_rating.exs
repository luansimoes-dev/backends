defmodule Shogi.Repo.Migrations.AddEloRating do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add(:rating, :integer, null: false, default: 1200)
    end

    alter table(:game_players) do
      add(:rating_before, :integer)
      add(:rating_after, :integer)
      add(:rating_change, :integer)
    end

    alter table(:games) do
      add(:rating_applied, :boolean, null: false, default: false)
    end
  end
end
