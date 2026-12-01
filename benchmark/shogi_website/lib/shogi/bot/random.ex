defmodule Shogi.Bot.Random do
  @moduledoc """
  Random legal-action bot for the first bot implementation.
  """

  alias Shogi.Game.Rules

  def choose_action(%{board: board}, side), do: choose_action(board, side)

  def choose_action(board, side) do
    case Rules.legal_actions(board, side) do
      [] -> :no_moves
      actions -> Enum.random(actions)
    end
  end
end
