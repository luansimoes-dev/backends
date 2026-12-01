defmodule Shogi.Game.ServerBotTest do
  use Shogi.DataCase, async: false

  alias Shogi.Accounts.User
  alias Shogi.Game.{Server, TimeControl}
  alias Shogi.Games
  alias Shogi.Repo

  import Shogi.AccountsFixtures

  test "bot joins as gote and persists metadata" do
    game_id = unique_game_id()
    {:ok, _pid} = Server.start_link(game_id: game_id, time_control: TimeControl.default())

    assert {:ok, :waiting} = Server.join(game_id, "human", :sente)
    assert {:ok, :playing} = Server.join_bot(game_id, :gote, :random)

    game = Server.state(game_id)
    assert game.bot_sides == %{gote: :random}
    assert String.starts_with?(game.players.gote, "bot-random-")

    record = Games.get_game_record_by_public_id(game_id) |> Repo.preload(:players)
    bot = Enum.find(record.players, &(&1.side == "gote"))
    assert bot.is_bot
    assert bot.bot_level == "random"
    assert bot.user_id == nil
  end

  test "bot does not play out of turn" do
    game_id = unique_game_id()
    {:ok, _pid} = Server.start_link(game_id: game_id, time_control: TimeControl.default())

    assert {:ok, :waiting} = Server.join(game_id, "human", :sente)
    assert {:ok, :playing} = Server.join_bot(game_id, :gote, :random)

    Process.sleep(950)

    assert Server.state(game_id).move_count == 0
    assert Games.list_moves(game_id) == []
  end

  test "bot plays automatically on its turn and move is persisted for replay" do
    game_id = unique_game_id()
    {:ok, _pid} = Server.start_link(game_id: game_id, time_control: TimeControl.default())

    assert {:ok, :waiting} = Server.join(game_id, "human", :sente)
    assert {:ok, :playing} = Server.join_bot(game_id, :gote, :random)
    assert {:ok, _game} = Server.move(game_id, "human", {6, 4}, {5, 4})

    Process.sleep(950)

    game = Server.state(game_id)
    assert game.move_count >= 2
    assert game.turn == :sente

    moves = Games.list_moves(game_id)
    assert length(moves) >= 2
    assert Enum.any?(moves, &String.starts_with?(&1.player_id, "bot-random-"))
    assert Enum.all?(moves, &is_map(&1.board_after))
  end

  test "bot does not play after game is finished" do
    game_id = unique_game_id()
    {:ok, _pid} = Server.start_link(game_id: game_id, time_control: TimeControl.default())

    assert {:ok, :waiting} = Server.join(game_id, "human", :sente)
    assert {:ok, :playing} = Server.join_bot(game_id, :gote, :random)
    assert {:ok, finished} = Server.resign(game_id, "human")

    Process.sleep(950)

    assert Server.state(game_id).move_count == finished.move_count
  end

  test "game against bot does not change logged user rating" do
    user = user_fixture()
    game_id = unique_game_id()
    {:ok, _pid} = Server.start_link(game_id: game_id, time_control: TimeControl.default())

    assert {:ok, :waiting} = Server.join(game_id, "human", :sente, user.id)
    assert {:ok, :playing} = Server.join_bot(game_id, :gote, :random)
    assert {:ok, _finished} = Server.resign(game_id, "human")

    assert Repo.get!(User, user.id).rating == 1200

    record = Games.get_game_record_by_public_id(game_id) |> Repo.preload(:players)
    assert record.rating_applied
    assert Enum.all?(record.players, &is_nil(&1.rating_before))
    assert Enum.all?(record.players, &is_nil(&1.rating_after))
    assert Enum.all?(record.players, &is_nil(&1.rating_change))
  end

  defp unique_game_id do
    "bot-#{System.unique_integer([:positive])}-#{System.system_time(:millisecond)}"
  end
end
