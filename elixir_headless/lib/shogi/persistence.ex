defmodule Shogi.Persistence do
  import Ecto.Query
  @moduledoc "Persistência transacional de snapshots e respostas idempotentes."

  def create(state, request_id \\ nil) do
    transaction(fn -> persist_game(state); persist_request(state.game_id, request_id, %{success: true, state: snapshot(state)}) end)
  end

  def commit(state, response, request_id) do
    started = System.monotonic_time()
    result = transaction(fn ->
      persist_game(state)
      persist_request(state.game_id, request_id, response)
    end)
    :telemetry.execute([:shogi, :persistence], %{duration: System.monotonic_time() - started}, %{game_id: state.game_id})
    result
  end

  def load(game_id) do
    case Shogi.Repo.get_by(Shogi.Games.GameRecord, game_id: game_id) do
      nil -> :not_found
      record ->
        state = decode(record.state)
        requests = Shogi.Repo.all(from(r in "game_requests", where: r.game_id == ^game_id, select: {r.request_id, r.response}))
          |> Map.new(fn {request_id, response} -> {request_id, decode(response)} end)
        {:ok, %{state | requests: requests}}
    end
  rescue
    _ -> :not_found
  end

  defp transaction(fun) do
    case Shogi.Repo.transaction(fun) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp persist_game(state) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    attrs = %{game_id: state.game_id, status: Atom.to_string(state.phase), turn: Atom.to_string(state.turn),
      state: encode(state), time_control: encode(state.time_control), clocks: encode(state.clocks), move_count: state.move_count,
      inserted_at: now, updated_at: now}
    Shogi.Repo.insert_all("games", [attrs], on_conflict: {:replace, [:status, :turn, :state, :time_control, :clocks, :move_count, :updated_at]}, conflict_target: [:game_id])
    :ok
  end

  defp persist_request(_game_id, request_id, _response) when request_id in [nil, ""], do: :ok
  defp persist_request(game_id, request_id, response) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    Shogi.Repo.insert_all("game_requests", [%{game_id: game_id, request_id: request_id, response: encode(response), inserted_at: now}], on_conflict: :nothing, conflict_target: [:game_id, :request_id])
    :ok
  end

  defp encode(term), do: %{"term" => Base.encode64(:erlang.term_to_binary(term))}
  defp decode(%{"term" => value}), do: :erlang.binary_to_term(Base.decode64!(value), [:safe])
  defp decode(value), do: value
  defp snapshot(state), do: Map.from_struct(state) |> Map.delete(:requests)
end
