defmodule Shogi.Repo.Migrations.AddUsernameToUsersAndDisplayNameToGamePlayers do
  use Ecto.Migration

  def up do
    alter table(:users) do
      add(:username, :string)
    end

    execute("UPDATE users SET username = 'user_' || id WHERE username IS NULL")

    alter table(:users) do
      modify(:username, :string, null: false)
    end

    create(unique_index(:users, ["lower(username)"], name: :users_username_lower_index))

    alter table(:game_players) do
      add(:display_name, :string)
    end
  end

  def down do
    alter table(:game_players) do
      remove(:display_name)
    end

    drop(index(:users, ["lower(username)"], name: :users_username_lower_index))

    alter table(:users) do
      remove(:username)
    end
  end
end
