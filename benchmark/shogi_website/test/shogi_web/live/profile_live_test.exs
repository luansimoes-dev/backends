defmodule ShogiWeb.ProfileLiveTest do
  use ShogiWeb.ConnCase, async: false

  alias Shogi.Game.{Board, Server, TimeControl}
  alias Shogi.Games

  import Shogi.AccountsFixtures

  test "/profile redirects guests to login", %{conn: conn} do
    assert {:error, redirect} = live(conn, ~p"/profile")
    assert {:redirect, %{to: path, flash: flash}} = redirect
    assert path == ~p"/users/log_in"
    assert %{"error" => "You must log in to access this page."} = flash
  end

  test "/profile shows user rating, game rating changes and replay link", %{conn: conn} do
    user = user_fixture()
    opponent = user_fixture()
    other_user = user_fixture()

    rated_game_id = create_finished_game(user, :sente, :sente, opponent)
    unrated_game_id = create_finished_game(user, :sente, :sente)
    other_game_id = create_finished_game(other_user, :gote, :gote)

    {:ok, _view, html} =
      conn
      |> log_in_user(user)
      |> live(~p"/profile")

    assert html =~ user.username
    refute html =~ user.email
    assert html =~ "Rating atual"
    assert html =~ "1216"
    assert html =~ "Total de partidas"
    assert html =~ "Vitórias"
    assert html =~ "Vitória vs #{opponent.username}"
    assert html =~ "+16"
    assert html =~ "1200 → 1216"
    assert html =~ "sem rating"
    assert html =~ "Desistência"
    assert html =~ ~s(href="/game/#{rated_game_id}/replay")
    assert html =~ ~s(href="/game/#{unrated_game_id}/replay")
    refute html =~ ~s(/game/#{other_game_id}/replay)
  end

  defp create_finished_game(user, user_side, winner, opponent \\ nil) do
    game_id = "profile-#{System.unique_integer([:positive])}"
    sente_player = "sente-#{System.unique_integer([:positive])}"
    gote_player = "gote-#{System.unique_integer([:positive])}"

    state = %Server{
      game_id: game_id,
      board: Board.new(),
      turn: :sente,
      phase: :playing,
      winner: nil,
      result_reason: nil,
      resigned_by: nil,
      timed_out_side: nil,
      time_control: TimeControl.default(),
      clocks: %{sente: 600, gote: 600},
      players: %{sente: sente_player, gote: gote_player},
      move_count: 0,
      last_move: nil
    }

    assert {:ok, _record} = Games.create_game_record(game_id, state)

    assert {:ok, _player} =
             Games.add_or_update_player(
               game_id,
               sente_player,
               :sente,
               user_id(user_side, :sente, user, opponent),
               display_name: display_name_for(:sente, user_side, user, opponent)
             )

    assert {:ok, _player} =
             Games.add_or_update_player(
               game_id,
               gote_player,
               :gote,
               user_id(user_side, :gote, user, opponent),
               display_name: display_name_for(:gote, user_side, user, opponent)
             )

    loser = opposite_side(winner)
    loser_player = if loser == :sente, do: sente_player, else: gote_player

    finished_state = %{
      state
      | phase: :finished,
        winner: winner,
        result_reason: :resignation,
        resigned_by: loser,
        move_count: 1,
        last_move: :resign
    }

    assert {:ok, _result} =
             Games.record_move_and_update_game(
               game_id,
               %{
                 move_number: 1,
                 player_id: loser_player,
                 side: loser,
                 kind: :resign,
                 promoted: false,
                 result_after: :resignation
               },
               finished_state
             )

    game_id
  end

  defp display_name_for(side, user_side, user, opponent) do
    cond do
      side == user_side -> user.username
      opponent -> opponent.username
      true -> "Convidado"
    end
  end

  defp user_id(user_side, side, user, _opponent) when user_side == side, do: user.id
  defp user_id(_user_side, _side, _user, nil), do: nil
  defp user_id(_user_side, _side, _user, opponent), do: opponent.id

  defp opposite_side(:sente), do: :gote
  defp opposite_side(:gote), do: :sente
end
