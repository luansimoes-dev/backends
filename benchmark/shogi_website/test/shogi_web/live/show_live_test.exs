defmodule ShogiWeb.ShowLiveTest do
  use ShogiWeb.ConnCase, async: false

  alias Shogi.Game.Server, as: GameServer
  alias Shogi.Games
  alias Shogi.Repo

  import Shogi.AccountsFixtures

  test "logged user joining a game persists user_id", %{conn: conn} do
    user = user_fixture()
    game_id = unique_game_id()
    player_id = "player-logged-" <> unique_id()

    conn =
      conn
      |> log_in_user(user)
      |> put_session(:player_id, player_id)

    {:ok, view, _html} = live(conn, ~p"/game/#{game_id}")
    html = render_click(view, "join", %{"side" => "sente"})

    assert html =~ user.username
    refute html =~ user.email

    record = Games.get_game_record_by_public_id(game_id) |> Repo.preload(:players)
    player = Enum.find(record.players, &(&1.player_id == player_id))

    assert player.user_id == user.id
    assert player.display_name == user.username
  end

  test "logged user joining updates game state display_names", %{conn: conn} do
    user = user_fixture(username: "StateName#{unique_id()}")
    game_id = unique_game_id()
    player_id = "player-state-" <> unique_id()

    conn =
      conn
      |> log_in_user(user)
      |> put_session(:player_id, player_id)

    {:ok, view, _html} = live(conn, ~p"/game/#{game_id}")
    render_click(view, "join", %{"side" => "sente"})

    assert GameServer.state(game_id).display_names.sente == user.username

    record = Games.get_game_record_by_public_id(game_id)
    assert get_in(record.state, ["display_names", "sente"]) == user.username
  end

  test "game screen prefers game_players display_name over stale state display_names", %{
    conn: conn
  } do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    assert {:ok, _pid} = GameServer.start_link(game_id: game_id)

    assert {:ok, :waiting} =
             GameServer.join(game_id, sente_player, :sente, nil, display_name: "luan")

    assert {:ok, :playing} =
             GameServer.join(game_id, gote_player, :gote, nil, display_name: "Morvan")

    corrupt_display_names(game_id)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, _view, html} = live(conn, ~p"/game/#{game_id}")

    assert html =~ "luan"
    assert html =~ "Morvan"
  end

  test "guest, bot and empty sides use public fallback names", %{conn: conn} do
    empty_game_id = unique_game_id()
    {:ok, _view, html} = live(conn, ~p"/game/#{empty_game_id}")
    assert html =~ "Aguardando"

    bot_game_id = unique_game_id()
    human = "human-" <> unique_id()
    assert {:ok, _pid} = GameServer.start_link(game_id: bot_game_id)
    assert {:ok, :waiting} = GameServer.join(bot_game_id, human, :sente)
    assert {:ok, :playing} = GameServer.join_bot(bot_game_id, :gote, :random)

    conn = init_test_session(conn, %{player_id: human})
    {:ok, _view, html} = live(conn, ~p"/game/#{bot_game_id}")

    assert html =~ "Convidado"
    assert html =~ "Bot Aleatório"
  end

  test "clicking the same hand piece toggles drop selection", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)
    put_hand_piece(game_id, :sente, :gold)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, view, _html} = live(conn, ~p"/game/#{game_id}")

    html = render_click(view, "select_drop", %{"type" => "gold", "side" => "sente"})
    assert html =~ "selected-drop"
    refute html =~ "Peça da mão selecionada"
    refute html =~ "Cancelar"

    html = render_click(view, "select_drop", %{"type" => "gold", "side" => "sente"})
    refute html =~ "selected-drop"
  end

  test "cancel selection clears selected hand piece", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)
    put_hand_piece(game_id, :sente, :gold)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, view, _html} = live(conn, ~p"/game/#{game_id}")

    render_click(view, "select_drop", %{"type" => "gold", "side" => "sente"})
    html = render_click(view, "cancel_selection")

    refute html =~ "Peça da mão selecionada"
  end

  test "clicking own board piece while drop is selected selects board piece", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)
    put_hand_piece(game_id, :sente, :gold)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, view, _html} = live(conn, ~p"/game/#{game_id}")

    render_click(view, "select_drop", %{"type" => "gold", "side" => "sente"})
    html = render_click(view, "square", %{"row" => "6", "col" => "0"})

    refute html =~ "Peça da mão selecionada"
    assert html =~ "row 6, col 0"
  end

  test "selected hand piece drops on empty square and clears selection", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)
    put_hand_piece(game_id, :sente, :gold)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, view, _html} = live(conn, ~p"/game/#{game_id}")

    render_click(view, "select_drop", %{"type" => "gold", "side" => "sente"})
    html = render_click(view, "square", %{"row" => "4", "col" => "4"})

    refute html =~ "Peça da mão selecionada"

    assert Shogi.Game.Board.get(GameServer.state(game_id).board, {4, 4}) == %{
             type: :gold,
             owner: :sente
           }
  end

  test "selected hand piece does not drop on occupied opponent square", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)
    put_hand_piece(game_id, :sente, :gold)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, view, _html} = live(conn, ~p"/game/#{game_id}")

    render_click(view, "select_drop", %{"type" => "gold", "side" => "sente"})
    html = render_click(view, "square", %{"row" => "2", "col" => "0"})

    assert html =~ "Escolha uma casa vazia para colocar a peça."
    assert html =~ "selected-drop"
  end

  test "pending promotion blocks hand selection", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)
    replace_board_for_optional_promotion(game_id)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, view, _html} = live(conn, ~p"/game/#{game_id}")

    render_click(view, "square", %{"row" => "3", "col" => "0"})
    html = render_click(view, "square", %{"row" => "2", "col" => "0"})
    assert html =~ "Deseja promover esta peça?"

    html = render_click(view, "select_drop", %{"type" => "gold", "side" => "sente"})
    assert html =~ "Escolha se deseja promover antes de continuar."
    refute html =~ "Peça da mão selecionada"
  end

  test "sente sees row 0 col 0 first and own pieces upright", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, _view, html} = live(conn, ~p"/game/#{game_id}")

    assert first_square_attrs(html) == {"0", "0"}
    assert html =~ "piece gote opponent-piece"
    assert html =~ "piece sente own-piece"
  end

  test "gote sees row 8 col 8 first and keeps backend coordinates in click values", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)

    conn = init_test_session(conn, %{player_id: gote_player})
    {:ok, _view, html} = live(conn, ~p"/game/#{game_id}")

    assert first_square_attrs(html) == {"8", "8"}
    assert html =~ "piece gote own-piece"
    assert html =~ "piece sente opponent-piece"
  end

  test "resign button shows confirmation and result", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, view, html} = live(conn, ~p"/game/#{game_id}")

    assert html =~ "Desistir"

    html = render_click(view, "request_resign")
    assert html =~ "Tem certeza que deseja desistir?"

    html = render_click(view, "confirm_resign")
    assert html =~ "Voce perdeu."
    assert html =~ "Voce desistiu."
    refute html =~ ~s(phx-click="request_resign")
  end

  test "finished game shows result modal and hides resign button", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)
    assert {:ok, _game} = GameServer.resign(game_id, gote_player)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, _view, html} = live(conn, ~p"/game/#{game_id}")

    assert html =~ "Voce venceu!"
    assert html =~ "O adversario desistiu."
    refute html =~ ~s(phx-click="request_resign")
  end

  test "shows clocks and active clock", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, _view, html} = live(conn, ~p"/game/#{game_id}")

    assert html =~ "10:00"
    assert html =~ "clock active"
  end

  test "gote sees own clock at bottom", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)

    conn = init_test_session(conn, %{player_id: gote_player})
    {:ok, _view, html} = live(conn, ~p"/game/#{game_id}")

    assert html =~ ~s(bottom-clock)
    assert html =~ "Gote"
  end

  test "low time clock receives low-time class", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)
    replace_clocks(game_id, %{sente: 10, gote: 600})

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, _view, html} = live(conn, ~p"/game/#{game_id}")

    assert html =~ "low-time"
    assert html =~ "0:10"
  end

  test "timeout result explains time loss", %{conn: conn} do
    game_id = unique_game_id()
    sente_player = "player-sente-" <> unique_id()
    gote_player = "player-gote-" <> unique_id()

    start_joined_game(game_id, sente_player, gote_player)
    finish_by_timeout(game_id, :sente)

    conn = init_test_session(conn, %{player_id: sente_player})
    {:ok, _view, html} = live(conn, ~p"/game/#{game_id}")

    assert html =~ "Voce perdeu."
    assert html =~ "Voce perdeu por tempo."
  end

  defp start_joined_game(game_id, sente_player, gote_player) do
    assert {:ok, _pid} = GameServer.start_link(game_id: game_id)
    assert {:ok, :waiting} = GameServer.join(game_id, sente_player, :sente)
    assert {:ok, :playing} = GameServer.join(game_id, gote_player, :gote)
  end

  defp corrupt_display_names(game_id) do
    [{pid, _}] = Registry.lookup(Shogi.Game.Registry, game_id)

    state =
      :sys.replace_state(pid, fn state ->
        %{state | display_names: %{sente: "Convidado", gote: "Convidado"}}
      end)

    Games.save_game_state(game_id, state)
  end

  defp put_hand_piece(game_id, side, piece) do
    [{pid, _}] = Registry.lookup(Shogi.Game.Registry, game_id)

    :sys.replace_state(pid, fn state ->
      board = %{state.board | hands: Map.update!(state.board.hands, side, &[piece | &1])}
      %{state | board: board}
    end)
  end

  defp replace_board_for_optional_promotion(game_id) do
    [{pid, _}] = Registry.lookup(Shogi.Game.Registry, game_id)

    :sys.replace_state(pid, fn state ->
      board = %{
        squares: %{
          {8, 4} => %{type: :king, owner: :sente},
          {0, 4} => %{type: :king, owner: :gote},
          {3, 0} => %{type: :pawn, owner: :sente}
        },
        hands: %{sente: [:gold], gote: []}
      }

      %{state | board: board, turn: :sente, phase: :playing, winner: nil}
    end)
  end

  defp replace_clocks(game_id, clocks) do
    [{pid, _}] = Registry.lookup(Shogi.Game.Registry, game_id)

    :sys.replace_state(pid, fn state ->
      %{state | clocks: clocks, active_turn_started_at: nil}
    end)
  end

  defp finish_by_timeout(game_id, side) do
    [{pid, _}] = Registry.lookup(Shogi.Game.Registry, game_id)

    :sys.replace_state(pid, fn state ->
      %{
        state
        | phase: :finished,
          winner: opposite_side(side),
          result_reason: :timeout,
          timed_out_side: side,
          clocks: Map.put(state.clocks, side, 0),
          active_turn_started_at: nil
      }
    end)
  end

  defp opposite_side(:sente), do: :gote
  defp opposite_side(:gote), do: :sente

  defp first_square_attrs(html) do
    {:ok, document} = Floki.parse_document(html)

    [square | _] = Floki.find(document, ".shogi-board .square")

    row = square |> Floki.attribute("phx-value-row") |> List.first()
    col = square |> Floki.attribute("phx-value-col") |> List.first()

    {row, col}
  end

  defp unique_game_id, do: "game-live-" <> unique_id()

  defp unique_id do
    System.unique_integer([:positive]) |> Integer.to_string()
  end
end
