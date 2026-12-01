defmodule Shogi.Bot.RandomTest do
  use ExUnit.Case, async: true

  alias Shogi.Bot.Random
  alias Shogi.Game.{Board, Rules}

  test "choose_action returns a legal action" do
    board = Board.new()
    action = Random.choose_action(%{board: board}, :sente)

    assert action in Rules.legal_actions(board, :sente)
  end

  test "choose_action returns no_moves when no legal action exists" do
    board = %{squares: %{}, hands: %{sente: [], gote: []}}

    assert Random.choose_action(%{board: board}, :sente) == :no_moves
  end
end
