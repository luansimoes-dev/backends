defmodule Shogi.Games do
  @moduledoc """
  Persistencia de partidas, jogadores e lances de shogi.
  """

  import Ecto.Query

  alias Ecto.{Changeset, Multi}
  alias Shogi.Accounts.User
  alias Shogi.Game.{Board, TimeControl}
  alias Shogi.Games.{GameMove, GamePlayer, GameRecord}
  alias Shogi.Ratings.Elo
  alias Shogi.Repo

  require Logger

  def get_game_record_by_public_id(game_id) do
    Repo.get_by(GameRecord, game_id: game_id)
  end

  def get_game_record_by_public_id!(game_id) do
    Repo.get_by!(GameRecord, game_id: game_id)
  end

  def create_game_record(game_id, state) do
    attrs = game_attrs(game_id, state)

    %GameRecord{}
    |> GameRecord.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace_all_except, [:id, :inserted_at]},
      conflict_target: :game_id
    )
  end

  def save_game_state(game_id, state) do
    case get_game_record_by_public_id(game_id) do
      nil -> create_game_record(game_id, state)
      record -> record |> GameRecord.changeset(game_attrs(game_id, state)) |> Repo.update()
    end
  end

  def add_or_update_player(game_id, player_id, side, user_id \\ nil, opts \\ []) do
    with %GameRecord{} = game <- get_game_record_by_public_id(game_id) do
      attrs = %{
        game_record_id: game.id,
        player_id: player_id,
        user_id: user_id,
        side: serialize_side(side),
        display_name: Keyword.get(opts, :display_name) || default_display_name(player_id, opts),
        is_bot: Keyword.get(opts, :is_bot, false),
        bot_level: serialize_atom(Keyword.get(opts, :bot_level)),
        joined_at: DateTime.utc_now() |> DateTime.truncate(:second)
      }

      %GamePlayer{}
      |> GamePlayer.changeset(attrs)
      |> Repo.insert(
        on_conflict:
          {:replace,
           [:player_id, :user_id, :display_name, :joined_at, :updated_at, :is_bot, :bot_level]},
        conflict_target: [:game_record_id, :side]
      )
    else
      nil -> {:error, :game_not_found}
    end
  end

  defp default_display_name(_player_id, opts) do
    if Keyword.get(opts, :is_bot, false), do: "Bot Aleatório", else: "Convidado"
  end

  def player_display_names(game_id, state \\ nil) do
    players = players_for_display(game_id)
    users = users_by_id(players)

    [:sente, :gote]
    |> Enum.map(fn side -> {side, display_name_for_side(players, users, state, side)} end)
    |> Map.new()
  end

  defp players_for_display(game_id) do
    case get_game_record_by_public_id(game_id) do
      nil -> []
      %GameRecord{} = game -> Repo.preload(game, :players).players
    end
  end

  defp users_by_id(players) do
    user_ids =
      players
      |> Enum.map(& &1.user_id)
      |> Enum.filter(&is_integer/1)
      |> Enum.uniq()

    User
    |> where([u], u.id in ^user_ids)
    |> Repo.all()
    |> Map.new(&{&1.id, &1})
  end

  defp display_name_for_side(players, users, state, side) do
    side_string = serialize_side(side)
    player = Enum.find(players, &(&1.side == side_string))

    cond do
      valid_display_name?(player && player.display_name) ->
        player.display_name

      valid_state_display_name?(state_display_name(state, side)) ->
        state_display_name(state, side)

      player && player.user_id && Map.has_key?(users, player.user_id) ->
        users[player.user_id].username

      player && player.is_bot ->
        "Bot Aleatório"

      bot_side?(state, side) ->
        "Bot Aleatório"

      player || state_player_id(state, side) ->
        "Convidado"

      true ->
        "Aguardando"
    end
  end

  defp valid_display_name?(name), do: is_binary(name) and String.trim(name) != ""
  defp valid_state_display_name?("Convidado"), do: false
  defp valid_state_display_name?("Aguardando"), do: false
  defp valid_state_display_name?(name), do: valid_display_name?(name)

  defp state_display_name(nil, _side), do: nil

  defp state_display_name(state, side) do
    display_names = Map.get(state, :display_names, %{})
    Map.get(display_names, side) || Map.get(display_names, serialize_side(side))
  end

  defp state_player_id(nil, _side), do: nil
  defp state_player_id(state, side), do: Map.get(Map.get(state, :players, %{}), side)

  defp bot_side?(nil, _side), do: false
  defp bot_side?(state, side), do: Map.has_key?(Map.get(state, :bot_sides, %{}), side)

  def user_game_stats(user_id) do
    results =
      GamePlayer
      |> where([p], p.user_id == ^user_id)
      |> group_by([p], p.result)
      |> select([p], {p.result, count(p.id)})
      |> Repo.all()
      |> Map.new()

    %{
      total: Enum.reduce(results, 0, fn {_result, count}, acc -> acc + count end),
      wins: Map.get(results, "win", 0),
      losses: Map.get(results, "loss", 0)
    }
  end

  def list_user_games(user_id, limit \\ 20) do
    GamePlayer
    |> join(:inner, [p], g in assoc(p, :game))
    |> where([p, _g], p.user_id == ^user_id)
    |> order_by([_p, g], desc: g.inserted_at)
    |> limit(^limit)
    |> preload([_p, g], game: g)
    |> Repo.all()
    |> Repo.preload(game: :players)
  end

  def record_move_and_update_game(game_id, move_attrs, new_state) do
    Multi.new()
    |> Multi.run(:game, fn repo, _changes ->
      case repo.get_by(GameRecord, game_id: game_id) do
        nil -> {:error, :game_not_found}
        game -> {:ok, game}
      end
    end)
    |> Multi.insert(:move, fn %{game: game} ->
      attrs =
        move_attrs
        |> stringify_move_attrs()
        |> Map.put(:game_record_id, game.id)
        |> Map.put(:clocks_after, serialize_clocks(new_state.clocks))
        |> Map.put(:board_after, serialize_board(new_state.board))

      GameMove.changeset(%GameMove{}, attrs)
    end)
    |> Multi.update(:game_update, fn %{game: game} ->
      GameRecord.changeset(game, game_attrs(game_id, new_state))
    end)
    |> maybe_update_player_results(new_state)
    |> maybe_apply_rating(new_state)
    |> Repo.transaction()
    |> case do
      {:ok, result} ->
        {:ok, result}

      {:error, step, reason, _changes} ->
        Logger.error("failed to persist game #{game_id} at #{inspect(step)}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  def list_moves(game_id) do
    with %GameRecord{} = game <- get_game_record_by_public_id(game_id) do
      GameMove
      |> where([m], m.game_record_id == ^game.id)
      |> order_by([m], asc: m.move_number)
      |> Repo.all()
    else
      nil -> []
    end
  end

  def get_move(game_id, move_number) do
    with %GameRecord{} = game <- get_game_record_by_public_id(game_id) do
      Repo.get_by(GameMove, game_record_id: game.id, move_number: move_number)
    else
      nil -> nil
    end
  end

  def get_last_move(game_id) do
    with %GameRecord{} = game <- get_game_record_by_public_id(game_id),
         %GameMove{} = move <- last_move_record(game.id) do
      move_to_internal_last_move(move)
    else
      _ -> nil
    end
  end

  def restore_game_state(game_id) do
    with %GameRecord{} = game <- get_game_record_by_public_id(game_id),
         {:ok, state} <- deserialize_state(game.state) do
      {:ok, %{state | last_move: get_last_move(game_id)}}
    else
      nil -> {:error, :not_found}
      error -> error
    end
  end

  def serialize_state(state) do
    %{
      "schema_version" => 1,
      "game_id" => state.game_id,
      "board" => serialize_board(state.board),
      "turn" => serialize_side(state.turn),
      "phase" => serialize_atom(state.phase),
      "winner" => serialize_side(state.winner),
      "result_reason" => serialize_atom(state.result_reason),
      "resigned_by" => serialize_side(state.resigned_by),
      "timed_out_side" => serialize_side(state.timed_out_side),
      "time_control" => serialize_time_control(state.time_control),
      "clocks" => serialize_clocks(state.clocks),
      "players" => serialize_players(state.players),
      "bot_sides" => serialize_bot_sides(Map.get(state, :bot_sides, %{})),
      "display_names" => serialize_display_names(Map.get(state, :display_names, %{})),
      "move_count" => state.move_count
    }
  end

  def deserialize_state(map) when is_map(map) do
    with {:ok, board} <- deserialize_board(get_value(map, "board")),
         {:ok, turn} <- deserialize_side(get_value(map, "turn")),
         {:ok, phase} <- deserialize_phase(get_value(map, "phase")),
         {:ok, winner} <- deserialize_optional_side(get_value(map, "winner")),
         {:ok, resigned_by} <- deserialize_optional_side(get_value(map, "resigned_by")),
         {:ok, timed_out_side} <- deserialize_optional_side(get_value(map, "timed_out_side")),
         {:ok, result_reason} <-
           deserialize_optional_atom(get_value(map, "result_reason"), [
             nil,
             :checkmate,
             :resignation,
             :timeout
           ]),
         {:ok, players} <- deserialize_players(get_value(map, "players")),
         {:ok, bot_sides} <- deserialize_bot_sides(get_value(map, "bot_sides") || %{}),
         {:ok, display_names} <-
           deserialize_display_names(get_value(map, "display_names") || %{}),
         {:ok, clocks} <- deserialize_clocks(get_value(map, "clocks")) do
      {:ok,
       %Shogi.Game.Server{
         game_id: get_value(map, "game_id"),
         board: board,
         turn: turn,
         phase: phase,
         winner: winner,
         result_reason: result_reason,
         resigned_by: resigned_by,
         timed_out_side: timed_out_side,
         time_control: deserialize_time_control(get_value(map, "time_control")),
         clocks: clocks,
         active_turn_started_at: nil,
         clock_timer_ref: nil,
         players: players,
         bot_sides: bot_sides,
         display_names: display_names,
         move_count: get_value(map, "move_count") || 0,
         last_move: nil
       }}
    end
  end

  def deserialize_state(_map), do: {:error, :invalid_state}

  def serialize_board(board) do
    squares =
      board.squares
      |> Enum.map(fn {{row, col}, piece} ->
        %{
          "row" => row,
          "col" => col,
          "type" => serialize_atom(piece.type),
          "owner" => serialize_side(piece.owner),
          "promoted" => promoted_type?(piece.type)
        }
      end)
      |> Enum.sort_by(fn square -> {square["row"], square["col"]} end)

    %{
      "schema_version" => 1,
      "squares" => squares,
      "hands" => %{
        "sente" => Enum.map(board.hands.sente, &serialize_atom/1),
        "gote" => Enum.map(board.hands.gote, &serialize_atom/1)
      }
    }
  end

  def deserialize_board(%{} = map) do
    with {:ok, squares} <- deserialize_squares(get_value(map, "squares") || []),
         {:ok, hands} <- deserialize_hands(get_value(map, "hands") || %{}) do
      {:ok, %{squares: squares, hands: hands}}
    end
  end

  def deserialize_board(_map), do: {:error, :invalid_board}

  def serialize_side(nil), do: nil
  def serialize_side(side) when side in [:sente, :gote], do: Atom.to_string(side)

  def deserialize_side("sente"), do: {:ok, :sente}
  def deserialize_side("gote"), do: {:ok, :gote}
  def deserialize_side(:sente), do: {:ok, :sente}
  def deserialize_side(:gote), do: {:ok, :gote}
  def deserialize_side(_side), do: {:error, :invalid_side}

  def deserialize_optional_side(nil), do: {:ok, nil}
  def deserialize_optional_side(side), do: deserialize_side(side)

  defp game_attrs(game_id, state) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    finished? = state.phase == :finished

    %{
      game_id: game_id,
      status: serialize_atom(state.phase),
      winner_side: serialize_side(state.winner),
      result_reason: serialize_atom(state.result_reason),
      resigned_by: serialize_side(state.resigned_by),
      timed_out_side: serialize_side(state.timed_out_side),
      turn: serialize_side(state.turn),
      time_control: serialize_time_control(state.time_control),
      clocks: serialize_clocks(state.clocks),
      state: serialize_state(state),
      move_count: state.move_count,
      started_at: if(state.phase in [:playing, :finished], do: now),
      finished_at: if(finished?, do: now)
    }
  end

  defp stringify_move_attrs(attrs) do
    attrs
    |> Map.update(:side, nil, &serialize_side/1)
    |> Map.update(:kind, nil, &serialize_atom/1)
    |> Map.update(:piece_type, nil, &serialize_atom/1)
    |> Map.update(:captured_piece_type, nil, &serialize_atom/1)
    |> Map.update(:result_after, nil, &serialize_atom/1)
  end

  defp maybe_update_player_results(multi, %{phase: :finished, winner: winner})
       when winner in [:sente, :gote] do
    multi
    |> Multi.update_all(
      :winner_player,
      fn %{game: game} ->
        GamePlayer
        |> where([p], p.game_record_id == ^game.id and p.side == ^serialize_side(winner))
      end,
      set: [result: "win"]
    )
    |> Multi.update_all(
      :loser_player,
      fn %{game: game} ->
        GamePlayer
        |> where(
          [p],
          p.game_record_id == ^game.id and p.side == ^serialize_side(Board.opponent(winner))
        )
      end,
      set: [result: "loss"]
    )
  end

  defp maybe_update_player_results(multi, _state), do: multi

  defp maybe_apply_rating(multi, %{phase: :finished, winner: winner})
       when winner in [:sente, :gote] do
    Multi.run(multi, :rating, fn repo, %{game: game} ->
      if game.rating_applied do
        {:ok, :already_applied}
      else
        players = players_for_rating(repo, game.id)
        apply_rating_if_possible(repo, game, players, winner)
      end
    end)
  end

  defp maybe_apply_rating(multi, _state), do: multi

  defp players_for_rating(repo, game_record_id) do
    GamePlayer
    |> where([p], p.game_record_id == ^game_record_id and p.side in ["sente", "gote"])
    |> repo.all()
    |> Map.new(&{&1.side, &1})
  end

  defp apply_rating_if_possible(repo, game, %{"sente" => sente, "gote" => gote}, winner) do
    cond do
      sente.is_bot or gote.is_bot -> mark_rating_applied(repo, game, :bot_game)
      sente.user_id && gote.user_id -> apply_user_rating(repo, game, sente, gote, winner)
      true -> mark_rating_applied(repo, game, :not_rated)
    end
  end

  defp apply_rating_if_possible(repo, game, _players, _winner) do
    mark_rating_applied(repo, game, :missing_players)
  end

  defp apply_user_rating(repo, game, sente_player, gote_player, winner) do
    with %User{} = sente_user <- repo.get(User, sente_player.user_id),
         %User{} = gote_user <- repo.get(User, gote_player.user_id) do
      ratings = rating_pair(winner, sente_user, gote_user)

      with {:ok, _sente_user} <-
             repo.update(Changeset.change(sente_user, rating: ratings.sente.rating_after)),
           {:ok, _gote_user} <-
             repo.update(Changeset.change(gote_user, rating: ratings.gote.rating_after)),
           {:ok, _sente_player} <- update_player_rating(repo, sente_player, ratings.sente),
           {:ok, _gote_player} <- update_player_rating(repo, gote_player, ratings.gote),
           {:ok, _game} <- repo.update(Changeset.change(game, rating_applied: true)) do
        {:ok, :rated}
      end
    else
      nil -> mark_rating_applied(repo, game, :missing_user)
      {:error, changeset} -> {:error, changeset}
    end
  end

  defp rating_pair(:sente, sente_user, gote_user) do
    Elo.calculate_pair(sente_user.rating, gote_user.rating, :sente_win)
  end

  defp rating_pair(:gote, sente_user, gote_user) do
    Elo.calculate_pair(sente_user.rating, gote_user.rating, :gote_win)
  end

  defp update_player_rating(repo, player, rating) do
    repo.update(
      Changeset.change(player,
        rating_before: rating.rating_before,
        rating_after: rating.rating_after,
        rating_change: rating.rating_change
      )
    )
  end

  defp mark_rating_applied(repo, game, result) do
    case repo.update(Changeset.change(game, rating_applied: true)) do
      {:ok, _game} -> {:ok, result}
      {:error, changeset} -> {:error, changeset}
    end
  end

  defp last_move_record(game_record_id) do
    GameMove
    |> where([m], m.game_record_id == ^game_record_id)
    |> order_by([m], desc: m.move_number)
    |> limit(1)
    |> Repo.one()
  end

  defp move_to_internal_last_move(%GameMove{kind: "move"} = move) do
    {:move, {move.from_row, move.from_col}, {move.to_row, move.to_col}, move.promoted,
     deserialize_piece_type!(move.captured_piece_type)}
  end

  defp move_to_internal_last_move(%GameMove{kind: "drop"} = move) do
    {:drop, deserialize_piece_type!(move.piece_type), {move.to_row, move.to_col}}
  end

  defp move_to_internal_last_move(%GameMove{kind: kind}), do: String.to_atom(kind)

  defp serialize_atom(nil), do: nil
  defp serialize_atom(atom) when is_atom(atom), do: Atom.to_string(atom)
  defp serialize_atom(value) when is_binary(value), do: value

  defp deserialize_phase("waiting"), do: {:ok, :waiting}
  defp deserialize_phase("playing"), do: {:ok, :playing}
  defp deserialize_phase("finished"), do: {:ok, :finished}
  defp deserialize_phase(:waiting), do: {:ok, :waiting}
  defp deserialize_phase(:playing), do: {:ok, :playing}
  defp deserialize_phase(:finished), do: {:ok, :finished}
  defp deserialize_phase(_phase), do: {:error, :invalid_phase}

  defp deserialize_optional_atom(nil, allowed),
    do: if(nil in allowed, do: {:ok, nil}, else: {:error, :invalid_atom})

  defp deserialize_optional_atom(value, allowed) do
    atom = deserialize_piece_type!(value)
    if atom in allowed, do: {:ok, atom}, else: {:error, :invalid_atom}
  end

  defp serialize_time_control(time_control) do
    %{
      "id" => time_control.id,
      "label" => time_control.label,
      "initial_seconds" => time_control.initial_seconds,
      "increment_seconds" => time_control.increment_seconds
    }
  end

  defp deserialize_time_control(nil), do: TimeControl.default()

  defp deserialize_time_control(map) do
    %{
      id: get_value(map, "id") || TimeControl.default_id(),
      label: get_value(map, "label") || TimeControl.default().label,
      initial_seconds: get_value(map, "initial_seconds") || TimeControl.default().initial_seconds,
      increment_seconds:
        get_value(map, "increment_seconds") || TimeControl.default().increment_seconds
    }
  end

  defp serialize_clocks(clocks) do
    %{"sente" => clocks.sente, "gote" => clocks.gote}
  end

  defp deserialize_clocks(map) when is_map(map) do
    {:ok, %{sente: get_value(map, "sente") || 0, gote: get_value(map, "gote") || 0}}
  end

  defp deserialize_clocks(_map), do: {:error, :invalid_clocks}

  defp serialize_display_names(nil), do: %{}

  defp serialize_display_names(display_names) when is_map(display_names) do
    display_names
    |> Enum.map(fn {side, name} -> {serialize_side(side), name} end)
    |> Map.new()
  end

  defp deserialize_display_names(map) when is_map(map) do
    Enum.reduce_while(map, {:ok, %{}}, fn {side, name}, {:ok, acc} ->
      with {:ok, side} <- deserialize_side(side),
           true <- is_binary(name) do
        {:cont, {:ok, Map.put(acc, side, name)}}
      else
        _ -> {:halt, {:error, :invalid_display_names}}
      end
    end)
  end

  defp deserialize_display_names(_map), do: {:error, :invalid_display_names}

  defp serialize_bot_sides(nil), do: %{}

  defp serialize_bot_sides(bot_sides) when is_map(bot_sides) do
    bot_sides
    |> Enum.map(fn {side, level} -> {serialize_side(side), serialize_atom(level)} end)
    |> Map.new()
  end

  defp deserialize_bot_sides(map) when is_map(map) do
    Enum.reduce_while(map, {:ok, %{}}, fn {side, level}, {:ok, acc} ->
      with {:ok, side} <- deserialize_side(side),
           {:ok, level} <- deserialize_bot_level(level) do
        {:cont, {:ok, Map.put(acc, side, level)}}
      else
        _ -> {:halt, {:error, :invalid_bot_sides}}
      end
    end)
  end

  defp deserialize_bot_sides(_map), do: {:error, :invalid_bot_sides}

  defp deserialize_bot_level("random"), do: {:ok, :random}
  defp deserialize_bot_level(:random), do: {:ok, :random}
  defp deserialize_bot_level(_level), do: {:error, :invalid_bot_level}

  defp serialize_players(players) do
    %{"sente" => players.sente, "gote" => players.gote}
  end

  defp deserialize_players(map) when is_map(map) do
    {:ok, %{sente: get_value(map, "sente"), gote: get_value(map, "gote")}}
  end

  defp deserialize_players(_map), do: {:error, :invalid_players}

  defp deserialize_squares(squares) when is_list(squares) do
    squares
    |> Enum.reduce_while({:ok, %{}}, fn square, {:ok, acc} ->
      with row when is_integer(row) <- get_value(square, "row"),
           col when is_integer(col) <- get_value(square, "col"),
           {:ok, owner} <- deserialize_side(get_value(square, "owner")),
           {:ok, type} <- deserialize_piece_type(get_value(square, "type")) do
        {:cont, {:ok, Map.put(acc, {row, col}, %{type: type, owner: owner})}}
      else
        _ -> {:halt, {:error, :invalid_square}}
      end
    end)
  end

  defp deserialize_squares(_squares), do: {:error, :invalid_squares}

  defp deserialize_hands(map) when is_map(map) do
    with {:ok, sente} <- deserialize_piece_list(get_value(map, "sente") || []),
         {:ok, gote} <- deserialize_piece_list(get_value(map, "gote") || []) do
      {:ok, %{sente: sente, gote: gote}}
    end
  end

  defp deserialize_hands(_map), do: {:error, :invalid_hands}

  defp deserialize_piece_list(list) when is_list(list) do
    list
    |> Enum.reduce_while({:ok, []}, fn type, {:ok, acc} ->
      case deserialize_piece_type(type) do
        {:ok, type} -> {:cont, {:ok, [type | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, list} -> {:ok, Enum.reverse(list)}
      error -> error
    end
  end

  defp deserialize_piece_type(type) do
    atom = deserialize_piece_type!(type)

    if atom in [
         :king,
         :rook,
         :bishop,
         :gold,
         :silver,
         :knight,
         :lance,
         :pawn,
         :promoted_rook,
         :promoted_bishop,
         :promoted_silver,
         :promoted_knight,
         :promoted_lance,
         :promoted_pawn
       ],
       do: {:ok, atom},
       else: {:error, :invalid_piece_type}
  end

  defp deserialize_piece_type!(nil), do: nil
  defp deserialize_piece_type!(type) when is_atom(type), do: type

  defp deserialize_piece_type!(type) when is_binary(type) do
    case type do
      "king" -> :king
      "rook" -> :rook
      "bishop" -> :bishop
      "gold" -> :gold
      "silver" -> :silver
      "knight" -> :knight
      "lance" -> :lance
      "pawn" -> :pawn
      "promoted_rook" -> :promoted_rook
      "promoted_bishop" -> :promoted_bishop
      "promoted_silver" -> :promoted_silver
      "promoted_knight" -> :promoted_knight
      "promoted_lance" -> :promoted_lance
      "promoted_pawn" -> :promoted_pawn
      "checkmate" -> :checkmate
      "resignation" -> :resignation
      "timeout" -> :timeout
      _ -> :invalid
    end
  end

  defp promoted_type?(type),
    do:
      type in [
        :promoted_rook,
        :promoted_bishop,
        :promoted_silver,
        :promoted_knight,
        :promoted_lance,
        :promoted_pawn
      ]

  defp get_value(map, key) when is_map(map),
    do: Map.get(map, key) || Map.get(map, String.to_atom(key))
end
