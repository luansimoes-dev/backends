defmodule Shogi.Grpc.Service do
  @moduledoc "Handler fino; os mapas aqui representam mensagens protobuf decodificadas."
  alias Shogi.Game.{Router, Server}
  alias Shogi.Grpc.Mapper
  def create_game(%{game_id: id, time_control_id: tc} = req) do
    case Router.ensure(id, create: true, time_control_id: tc) do
      {:ok, pid} -> case Server.create(pid, tc, seed_state(Map.get(req, :seed_state))) do {:ok, created} -> response(:create, req, created); {:error, r} -> failure(r) end
      {:error, r} -> failure(r)
    end
  end
  def join_game(req), do: command(req.meta.game_id, {:join, meta(req.meta), req.player_id, side(req.side), Map.get(req, :display_name, "Convidado")})
  def get_state(%{game_id: id}) do
    case Router.ensure(id) do
      {:ok, pid} -> case Server.state(pid) do {:ok, s} -> %{success: true, state: Mapper.state(s)}; {:error, r} -> failure(r) end
      {:error, r} -> failure(r)
    end
  end
  def move(req), do: command(req.meta.game_id, {:move, meta(req.meta), req.player_id, position(req.from), position(req.to), req.promote})
  def drop(req), do: command(req.meta.game_id, {:drop, meta(req.meta), req.player_id, type(req.piece_type), position(req.to)})
  def resign(req), do: command(req.meta.game_id, {:resign, meta(req.meta), req.player_id})
  def reconnect(%{game_id: id}), do: get_state(%{game_id: id})
  def get_history(%{game_id: id, from_move_number: from, limit: limit}) do
    case Router.ensure(id) do
      {:ok, pid} -> case Server.history(pid, from, limit) do {:ok, moves} -> %{game_id: id, moves: moves}; {:error, r} -> %{game_id: id, error: Mapper.error(r)} end
      {:error, r} -> %{game_id: id, error: Mapper.error(r)}
    end
  end
  def ping(%{game_id: ""}), do: %{available: true, current_version: 0}
  def ping(%{game_id: id}) do
    case Horde.Registry.lookup(Shogi.GameRegistry, id) do
      [{pid, _}] ->
        {:ok, s} = Server.state(pid)
        %{available: true, current_version: s.version}
      _ -> %{available: false, current_version: 0}
    end
  end
  defp command(id, msg) do
    case Router.ensure(id) do
      {:ok, pid} -> reply(Server.command(pid, msg))
      {:error, reason} -> failure(reason)
    end
  end
  defp reply({:ok, %{state: state} = r}), do: %{r | state: Mapper.state(state)}
  defp reply({:ok, r}), do: r
  defp reply({:error, reason}), do: %{success: false, error: Mapper.error(reason)}
  defp response(_, req, r), do: %{request_id: Map.get(req, :request_id, ""), success: true, state: Mapper.state(r)}
  defp failure(reason), do: %{success: false, error: Mapper.error(reason)}
  defp meta(m), do: %{request_id: Map.get(m, :request_id, ""), expected_version: Map.get(m, :expected_version), game_id: Map.get(m, :game_id, "")}
  defp position(%{row: row, col: col}), do: {row, col}
  defp position(pos), do: pos
  defp side(:SENTE), do: :sente
  defp side(:GOTE), do: :gote
  defp side(value), do: value
  defp type(value) when is_atom(value), do: value |> Atom.to_string() |> String.downcase() |> String.to_atom()
  defp seed_state(nil), do: nil
  defp seed_state(%{board: board} = s) do
    squares = Enum.reduce(board.squares, %{}, fn square, acc ->
      pos = square.position
      piece = square.piece
      Map.put(acc, {pos.row, pos.col}, %{type: type_atom(piece.type), owner: side(piece.owner)})
    end)
    hands = Enum.reduce(board.hands, %{sente: [], gote: []}, fn hand, acc -> Map.put(acc, side(hand.owner), Enum.map(hand.pieces, &type_atom/1)) end)
    players = Enum.reduce(s.players, %{}, fn player, acc -> Map.put(acc, side(player.side), %{side: side(player.side), player_id: player.player_id, display_name: if(player.display_name == "", do: "Convidado", else: player.display_name), is_bot: player.is_bot}) end)
    %{version: s.version, phase: phase(s.phase), turn: side(s.turn), winner: nullable_side(s.winner), result_reason: nullable_reason(s.result_reason), resigned_by: nullable_side(s.resigned_by), timed_out_side: nullable_side(s.timed_out_side), move_count: s.move_count, board: %{squares: squares, hands: hands}, players: players}
  end
  defp type_atom(v) when is_atom(v), do: v |> Atom.to_string() |> String.downcase() |> String.to_atom()
  defp phase(:PLAYING), do: :playing; defp phase(:FINISHED), do: :finished; defp phase(_), do: :waiting
  defp nullable_side(:SIDE_UNSPECIFIED), do: nil; defp nullable_side(v), do: side(v)
  defp nullable_reason(:RESULT_REASON_UNSPECIFIED), do: nil; defp nullable_reason(v), do: v |> Atom.to_string() |> String.downcase() |> String.to_atom()
end
