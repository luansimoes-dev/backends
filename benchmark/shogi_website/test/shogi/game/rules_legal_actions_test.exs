defmodule Shogi.Game.RulesLegalActionsTest do
  use ExUnit.Case, async: true

  alias Shogi.Game.{Board, Rules}

  test "initial position has legal actions for sente including pawn moves" do
    actions = Rules.legal_actions(Board.new(), :sente)

    assert actions != []
    assert {:move, {6, 0}, {5, 0}, [promote: false]} in actions
  end

  test "legal_actions includes drops when side has pieces in hand" do
    board = %{
      squares: %{
        {8, 4} => %{type: :king, owner: :sente},
        {0, 4} => %{type: :king, owner: :gote}
      },
      hands: %{sente: [:gold], gote: []}
    }

    assert {:drop, :gold, {4, 4}} in Rules.legal_actions(board, :sente)
  end

  test "legal_actions does not include illegal occupied or backwards pawn moves" do
    actions = Rules.legal_actions(Board.new(), :sente)

    refute {:move, {6, 0}, {7, 0}, [promote: false]} in actions
    refute {:move, {8, 0}, {8, 1}, [promote: false]} in actions
  end
end
