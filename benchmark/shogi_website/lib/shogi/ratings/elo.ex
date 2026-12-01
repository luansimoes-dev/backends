defmodule Shogi.Ratings.Elo do
  @moduledoc """
  Simple Elo rating calculations.
  """

  @default_k_factor 32

  def calculate(player_rating, opponent_rating, result, opts \\ [])
      when is_integer(player_rating) and is_integer(opponent_rating) do
    k_factor = Keyword.get(opts, :k_factor, @default_k_factor)
    expected_score = expected_score(player_rating, opponent_rating)
    actual_score = actual_score(result)
    rating_after = round(player_rating + k_factor * (actual_score - expected_score))

    %{
      rating_before: player_rating,
      rating_after: rating_after,
      rating_change: rating_after - player_rating,
      expected_score: expected_score
    }
  end

  def calculate_pair(sente_rating, gote_rating, result, opts \\ []) do
    {sente_result, gote_result} = pair_results(result)

    %{
      sente: calculate(sente_rating, gote_rating, sente_result, opts),
      gote: calculate(gote_rating, sente_rating, gote_result, opts)
    }
  end

  def calculate_match(winner_rating, loser_rating, opts \\ []) do
    %{
      winner: calculate(winner_rating, loser_rating, :win, opts),
      loser: calculate(loser_rating, winner_rating, :loss, opts)
    }
  end

  defp expected_score(player_rating, opponent_rating) do
    1 / (1 + :math.pow(10, (opponent_rating - player_rating) / 400))
  end

  defp actual_score(:win), do: 1.0
  defp actual_score(:draw), do: 0.5
  defp actual_score(:loss), do: 0.0

  defp pair_results(:sente_win), do: {:win, :loss}
  defp pair_results(:gote_win), do: {:loss, :win}
  defp pair_results(:draw), do: {:draw, :draw}
end
