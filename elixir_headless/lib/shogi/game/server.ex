defmodule Shogi.Game.Server do
  use GenServer
  alias Shogi.Game.{Board, Rules, TimeControl}
  alias Shogi.Telemetry

  defstruct game_id: nil, board: nil, version: 0, phase: :waiting, turn: :sente,
    winner: nil, result_reason: nil, resigned_by: nil, timed_out_side: nil,
    move_count: 0, players: %{}, time_control: nil, clocks: %{}, history: [], requests: %{}

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: via(opts[:game_id]))
  def via(id), do: {:via, Horde.Registry, {Shogi.GameRegistry, id}}

  def create(server, time_control_id \\ "10_2", seed \\ nil),
    do: GenServer.call(server, {:create, time_control_id, seed})
  def command(server, command), do: GenServer.call(server, command)
  def state(server), do: GenServer.call(server, :state)
  def history(server, from, limit), do: GenServer.call(server, {:history, from, limit})

  @impl true
  def init(opts) do
    id = Keyword.fetch!(opts, :game_id)
    state = Keyword.get(opts, :state, new_state(id, Keyword.get(opts, :time_control_id, "10_2")))
    Telemetry.execute([:game, :rehydrated], %{count: 1}, %{game_id: id})
    {:ok, state}
  end

  @impl true
  def handle_call({:create, id}, from, state), do: handle_call({:create, id, nil}, from, state)
  def handle_call({:create, id, seed}, _from, state) do
    with {:ok, tc} <- TimeControl.fetch(id) do
      seeded = if seed, do: apply_seed(state, seed), else: state
      next = %{seeded | time_control: tc, clocks: if(seed, do: Map.get(seed, :clocks, seeded.clocks), else: %{sente: tc.initial_seconds, gote: tc.initial_seconds})}
      case Shogi.Persistence.create(next) do
        :ok -> {:reply, {:ok, snapshot(next)}, next}
        {:error, reason} -> {:reply, {:error, reason}, state}
      end
    else
      _ -> {:reply, {:error, :invalid_time_control}, state}
    end
  end

  def handle_call(:state, _from, state), do: {:reply, {:ok, snapshot(state)}, state}
  def handle_call({:history, from, limit}, _from, state) do
    moves = state.history |> Enum.drop(max(from - 1, 0)) |> Enum.take(if(limit == 0, do: 1000, else: limit))
    {:reply, {:ok, moves}, state}
  end

  def handle_call({:join, meta, player_id, side, display_name}, _from, state) do
    mutate(state, meta, fn s ->
      cond do
        map_size(s.players) >= 2 -> {:error, :game_finished}
        Map.has_key?(s.players, side) -> {:error, :side_taken}
        Enum.any?(s.players, fn {_k, p} -> p.player_id == player_id end) -> {:error, :already_joined}
        side not in [:sente, :gote] -> {:error, :invalid_argument}
        true ->
          players = Map.put(s.players, side, %{side: side, player_id: player_id, display_name: display_name || "Convidado", is_bot: false})
          phase = if map_size(players) == 2, do: :playing, else: :waiting
          event = %{type: if(phase == :playing, do: :game_started, else: :player_joined), version: s.version + 1, side: side}
          {:ok, %{s | players: players, phase: phase}, event}
      end
    end)
  end

  def handle_call({:move, meta, player_id, from, to, promote}, _from, state), do: move(state, meta, player_id, from, to, promote)
  def handle_call({:drop, meta, player_id, type, to}, _from, state), do: drop(state, meta, player_id, type, to)
  def handle_call({:resign, meta, player_id}, _from, state), do: resign(state, meta, player_id)

  defp move(state, meta, player_id, from, to, promote) do
    mutate(state, meta, fn s ->
      with {:ok, side} <- player_side(s, player_id), :ok <- playing(s), :ok <- turn(s, side),
           true <- Rules.valid_move?(s.board, from, to, side),
           {:ok, board, captured} <- Board.move(s.board, from, to, promote) do
        piece = Board.get(s.board, from)
        next = Board.opponent(side)
        event = %{type: :move_applied, version: s.version + 1, move_number: s.move_count + 1, side: side,
          from: from, to: to, piece_type: piece.type, captured_piece_type: captured, promoted: promote}
        record = Map.merge(event, %{player_id: player_id, request_id: meta.request_id, kind: :move, notation: "#{inspect(from)}-#{inspect(to)}"})
        result = %{s | board: board, turn: next, move_count: s.move_count + 1, history: s.history ++ [record]}
        result = if Rules.checkmate?(board, next), do: %{result | phase: :finished, winner: side, result_reason: :checkmate}, else: result
        {:ok, result, event}
      else
        false -> {:error, :invalid_move}
        {:error, reason} -> {:error, reason}
      end
    end)
  end

  defp drop(state, meta, player_id, type, to) do
    mutate(state, meta, fn s ->
      with {:ok, side} <- player_side(s, player_id), :ok <- playing(s), :ok <- turn(s, side),
           true <- Rules.valid_drop?(s.board, type, to, side), {:ok, board} <- Board.drop(s.board, type, to, side) do
        event = %{type: :drop_applied, version: s.version + 1, move_number: s.move_count + 1, side: side, piece_type: type, to: to}
        {:ok, %{s | board: board, turn: Board.opponent(side), move_count: s.move_count + 1, history: s.history ++ [Map.merge(event, %{player_id: player_id, request_id: meta.request_id, kind: :drop})]}, event}
      else
        false -> {:error, :invalid_drop}
        {:error, reason} -> {:error, reason}
      end
    end)
  end

  defp resign(state, meta, player_id) do
    mutate(state, meta, fn s ->
      with {:ok, side} <- player_side(s, player_id), :ok <- playing(s) do
        event = %{type: :game_finished, version: s.version + 1, side: side, winner: Board.opponent(side), reason: :resignation, resigned_by: side, request_id: meta.request_id}
        {:ok, %{s | phase: :finished, winner: Board.opponent(side), result_reason: :resignation, resigned_by: side, move_count: s.move_count + 1}, event}
      else {:error, r} -> {:error, r} end
    end)
  end

  defp mutate(state, meta, fun) do
    started = System.monotonic_time()
    result = cond do
      Map.has_key?(state.requests, meta.request_id) -> {:ok, state.requests[meta.request_id], state}
      is_integer(meta.expected_version) and meta.expected_version != state.version -> {:error, :version_conflict}
      true ->
        case fun.(state) do
          {:ok, next, event} ->
            next = %{next | version: state.version + 1}
            response = %{success: true, state: snapshot(next), event: event}
            case Shogi.Persistence.commit(next, response, meta.request_id) do
              :ok -> {:ok, response, %{next | requests: if(meta.request_id in [nil, ""], do: next.requests, else: Map.put(next.requests, meta.request_id, response))}}
              {:error, reason} -> {:error, reason}
            end
          {:error, reason} -> {:error, reason}
        end
    end
    Telemetry.execute([:game, :command], %{duration: System.monotonic_time() - started}, %{game_id: state.game_id})
    case result do
      {:ok, response, next} -> {:reply, {:ok, response}, next}
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  defp apply_seed(state, seed) do
    struct(state, Map.take(seed, [:version, :phase, :turn, :winner, :result_reason, :resigned_by, :timed_out_side, :move_count, :board, :players]))
  end
  defp new_state(id, tc_id) do
    tc = TimeControl.get(tc_id)
    struct(__MODULE__, game_id: id, board: Board.new(), time_control: tc,
      clocks: %{sente: tc.initial_seconds, gote: tc.initial_seconds})
  end
  defp snapshot(s), do: Map.from_struct(s) |> Map.delete(:requests) |> Map.delete(:history)
  defp playing(%{phase: :playing}), do: :ok
  defp playing(%{phase: :finished}), do: {:error, :game_finished}
  defp playing(_), do: {:error, :game_not_started}
  defp turn(%{turn: side}, side), do: :ok
  defp turn(_, _), do: {:error, :not_your_turn}
  defp player_side(s, id) do
    case Enum.find(s.players, fn {_side, p} -> p.player_id == id end) do
      {side, _} -> {:ok, side}
      nil -> {:error, :not_a_player}
    end
  end
end
