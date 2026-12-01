defmodule Shogi.Grpc.Mapper do
  @moduledoc "Mapeamento puro e determinístico entre domínio e mensagens protobuf."
  @types [:king, :rook, :bishop, :gold, :silver, :knight, :lance, :pawn, :promoted_rook, :promoted_bishop, :promoted_silver, :promoted_knight, :promoted_lance, :promoted_pawn]

  def state(s) do
    %{game_id: s.game_id, version: s.version, phase: s.phase, turn: s.turn, winner: s.winner,
      result_reason: s.result_reason, resigned_by: s.resigned_by, timed_out_side: s.timed_out_side,
      move_count: s.move_count, board: board(s.board),
      players: s.players |> Map.values() |> Enum.sort_by(&side_order(&1.side)),
      time_control: s.time_control,
      clocks: s.clocks |> Enum.sort_by(fn {side, _} -> side_order(side) end) |> Enum.map(fn {side, seconds} -> %{side: side, remaining_seconds: seconds} end)}
  end

  def board(%{squares: squares, hands: hands}) do
    %{squares: squares |> Enum.sort_by(fn {{r, c}, _} -> {r, c} end) |> Enum.map(fn {{r, c}, p} -> %{row: r, col: c, type: p.type, owner: p.owner} end),
      hands: %{sente: Enum.sort_by(hands.sente, &type_order/1), gote: Enum.sort_by(hands.gote, &type_order/1)}}
  end

  def error(reason), do: %{code: code(reason), message: Atom.to_string(reason), retryable: reason in [:version_conflict, :unavailable]}
  def ping_response(%{available: available, current_version: version}), do: struct(Shogi.V1.PingResponse, available: available, current_version: version)

  def game_response(%{request_id: request_id, success: success, state: state, event: event, error: error}) do
    struct(Shogi.V1.GameResponse, request_id: request_id, success: success,
      state: if(state, do: game_state(state)), event: if(event, do: game_event(event)), error: if(error, do: api_error(error)))
  end
  def game_response(%{request_id: request_id, success: success, state: state, event: event}), do: struct(Shogi.V1.GameResponse, request_id: request_id, success: success, state: game_state(state), event: game_event(event))
  def game_response(%{request_id: request_id, success: success, state: state}), do: struct(Shogi.V1.GameResponse, request_id: request_id, success: success, state: game_state(state))
  def game_response(%{success: success, state: state, event: event}), do: struct(Shogi.V1.GameResponse, success: success, state: game_state(state), event: game_event(event))
  def game_response(%{state: state}), do: struct(Shogi.V1.GameResponse, success: true, state: game_state(state))
  def game_response(%{success: false, error: error}), do: struct(Shogi.V1.GameResponse, success: false, error: api_error(error))
  def history_response(%{game_id: game_id, moves: moves}), do: struct(Shogi.V1.HistoryResponse, game_id: game_id, moves: Enum.map(moves, &move_record/1))
  def history_response(%{game_id: game_id, error: error}), do: struct(Shogi.V1.HistoryResponse, game_id: game_id, error: api_error(error))

  defp move_record(m), do: struct(Shogi.V1.MoveRecord, move_number: m.move_number, player_id: m.player_id, side: side(m.side), kind: enum(m.kind), from: if(m[:from], do: struct(Shogi.V1.Position, row: elem(m.from, 0), col: elem(m.from, 1))), to: if(m[:to], do: struct(Shogi.V1.Position, row: elem(m.to, 0), col: elem(m.to, 1))), piece_type: enum(m.piece_type), captured_piece_type: enum(m.captured_piece_type), promoted: Map.get(m, :promoted, false), notation: Map.get(m, :notation, ""), request_id: Map.get(m, :request_id, ""))

  defp game_state(s), do: struct(Shogi.V1.GameState, game_id: s.game_id, version: s.version, phase: enum(s.phase), turn: side(s.turn), winner: side(s.winner), result_reason: enum(s.result_reason), resigned_by: side(s.resigned_by), timed_out_side: side(s.timed_out_side), move_count: s.move_count, board: struct(Shogi.V1.Board, squares: Enum.map(s.board.squares, &struct(Shogi.V1.Square, position: struct(Shogi.V1.Position, row: &1.row, col: &1.col), piece: struct(Shogi.V1.Piece, type: enum(&1.type), owner: side(&1.owner)))), hands: [struct(Shogi.V1.Hand, owner: :SENTE, pieces: Enum.map(s.board.hands.sente, &enum/1)), struct(Shogi.V1.Hand, owner: :GOTE, pieces: Enum.map(s.board.hands.gote, &enum/1))]), players: Enum.map(s.players, &struct(Shogi.V1.PlayerSlot, side: side(&1.side), player_id: &1.player_id, display_name: &1.display_name, is_bot: &1.is_bot)), time_control: struct(Shogi.V1.TimeControl, id: s.time_control.id, initial_seconds: s.time_control.initial_seconds, increment_seconds: s.time_control.increment_seconds), clocks: Enum.map(s.clocks, &struct(Shogi.V1.Clock, side: side(&1.side), remaining_seconds: &1.remaining_seconds)))
  defp game_event(%{type: type, version: version, move_number: move_number, side: event_side, from: from, to: to, piece_type: piece_type, captured_piece_type: captured, promoted: promoted}) do
    struct(Shogi.V1.GameEvent, type: enum(type), version: version, move_number: move_number, side: side(event_side), move: struct(Shogi.V1.MoveApplied, from: position(from), to: position(to), piece_type: enum(piece_type), captured_piece_type: enum(captured), promoted: promoted))
  end
  defp game_event(%{type: :drop_applied, version: version, move_number: move_number, side: event_side, piece_type: piece_type, to: to}) do
    struct(Shogi.V1.GameEvent, type: :DROP_APPLIED, version: version, move_number: move_number, side: side(event_side), drop: struct(Shogi.V1.DropApplied, piece_type: enum(piece_type), to: position(to)))
  end
  defp game_event(%{type: :game_finished, version: version, side: event_side, winner: winner, reason: reason, resigned_by: resigned_by}) do
    struct(Shogi.V1.GameEvent, type: :GAME_FINISHED, version: version, side: side(event_side), finished: struct(Shogi.V1.GameFinished, winner: side(winner), reason: enum(reason), resigned_by: side(resigned_by), timed_out_side: :SIDE_UNSPECIFIED))
  end
  defp game_event(_event), do: nil
  defp position({row, col}), do: struct(Shogi.V1.Position, row: row, col: col)
  defp position(nil), do: nil
  defp api_error(e), do: struct(Shogi.V1.ApiError, code: e.code, message: e.message, retryable: e.retryable)
  defp side(nil), do: :SIDE_UNSPECIFIED
  defp side(:sente), do: :SENTE
  defp side(:gote), do: :GOTE
  defp enum(nil), do: nil
  defp enum(:waiting), do: :WAITING
  defp enum(:playing), do: :PLAYING
  defp enum(:finished), do: :FINISHED
  defp enum(:checkmate), do: :CHECKMATE
  defp enum(:resignation), do: :RESIGNATION
  defp enum(:timeout), do: :TIMEOUT
  defp enum(type), do: type |> Atom.to_string() |> String.upcase() |> String.to_atom()
  defp side_order(:sente), do: 1
  defp side_order(:gote), do: 2
  defp type_order(t), do: Enum.find_index(@types, &(&1 == t)) || 99
  defp code(:version_conflict), do: :VERSION_CONFLICT
  defp code(:duplicate_request), do: :DUPLICATE_REQUEST
  defp code(:game_not_found), do: :GAME_NOT_FOUND
  defp code(:game_not_started), do: :GAME_NOT_STARTED
  defp code(:game_finished), do: :GAME_FINISHED_ERROR
  defp code(:side_taken), do: :SIDE_TAKEN
  defp code(:already_joined), do: :ALREADY_JOINED
  defp code(:not_a_player), do: :NOT_A_PLAYER
  defp code(:not_your_turn), do: :NOT_YOUR_TURN
  defp code(:not_your_piece), do: :NOT_YOUR_PIECE
  defp code(:invalid_move), do: :INVALID_MOVE
  defp code(:invalid_drop), do: :INVALID_DROP
  defp code(:invalid_time_control), do: :INVALID_TIME_CONTROL
  defp code(_), do: :INTERNAL_ERROR
end
