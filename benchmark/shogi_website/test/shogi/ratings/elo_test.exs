defmodule Shogi.Ratings.EloTest do
  use ExUnit.Case, async: true

  alias Shogi.Ratings.Elo

  test "equal ratings produce +16 for winner and -16 for loser" do
    pair = Elo.calculate_pair(1200, 1200, :sente_win)

    assert pair.sente.rating_before == 1200
    assert pair.sente.rating_after == 1216
    assert pair.sente.rating_change == 16
    assert pair.gote.rating_before == 1200
    assert pair.gote.rating_after == 1184
    assert pair.gote.rating_change == -16
  end

  test "higher rated player gains fewer points when winning" do
    result = Elo.calculate(1400, 1200, :win)

    assert result.rating_after > 1400
    assert result.rating_change < 16
  end

  test "lower rated player gains more points when winning" do
    result = Elo.calculate(1200, 1400, :win)

    assert result.rating_after > 1200
    assert result.rating_change > 16
  end

  test "loss calculates a negative rating change" do
    result = Elo.calculate(1200, 1200, :loss)

    assert result.rating_after == 1184
    assert result.rating_change == -16
  end

  test "draw keeps equal ratings unchanged" do
    result = Elo.calculate_pair(1200, 1200, :draw)

    assert result.sente.rating_after == 1200
    assert result.gote.rating_after == 1200
  end

  test "draw gives points to lower rating and removes from higher rating" do
    result = Elo.calculate_pair(1200, 1400, :draw)

    assert result.sente.rating_after > 1200
    assert result.gote.rating_after < 1400
  end
end
