defmodule Shogi.Game.Router do
  use GenServer
  require Logger
  alias Shogi.Game.Server

  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  def ensure(id, opts \\ []) do
    case lookup(id) do
      {:ok, [{pid, _} | _]} ->
        {:ok, pid}

      {:ok, []} ->
        case :global.trans({{__MODULE__, id}, self()}, fn -> ensure_missing(id, opts) end) do
          :aborted -> {:error, :cluster_unavailable}
          result -> result
        end

      {:error, _reason} = error ->
        error
    end
  end

  def call(id, message), do: with({:ok, pid} <- ensure(id), do: Server.command(pid, message))

  defp ensure_missing(id, opts) do
    case lookup(id) do
      {:ok, [{pid, _} | _]} ->
        {:ok, pid}

      {:ok, []} ->
        case Shogi.Persistence.load(id) do
          :not_found ->
            if Keyword.get(opts, :create, false),
              do: start(id, opts),
              else: {:error, :game_not_found}

          {:ok, state} ->
            start(id, Keyword.put(opts, :state, state))
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp start(id, opts) do
    spec = {Server, Keyword.merge([game_id: id], opts)}

    case Horde.DynamicSupervisor.start_child(Shogi.GameSupervisor, spec) do
      {:ok, pid} ->
        {:ok, pid}

      {:error, {:already_started, pid}} ->
        {:ok, pid}

      {:error, reason} ->
        case lookup(id) do
          {:ok, [{pid, _} | _]} -> {:ok, pid}
          {:ok, []} -> {:error, reason}
          {:error, _lookup_reason} = error -> error
        end
    end
  end

  defp lookup(id) do
    case Horde.Registry.lookup(Shogi.GameRegistry, id) do
      [] ->
        Node.list()
        |> Enum.reduce_while({[], []}, fn node, {entries, failures} ->
          case :rpc.call(node, Horde.Registry, :lookup, [Shogi.GameRegistry, id], 2_000) do
            remote_entries when is_list(remote_entries) ->
              if remote_entries == [],
                do: {:cont, {entries, failures}},
                else: {:halt, {remote_entries, failures}}

            {:badrpc, reason} ->
              {:cont, {entries, [{node, reason} | failures]}}

            other ->
              {:cont, {entries, [{node, {:unexpected_reply, other}} | failures]}}
          end
        end)
        |> case do
          {[_ | _] = entries, _failures} ->
            {:ok, entries}

          {[], []} ->
            {:ok, []}

          {[], failures} ->
            Logger.error(
              "Horde Registry lookup failed on connected nodes: #{inspect(Enum.reverse(failures))}"
            )

            {:error, :cluster_unavailable}
        end

      entries ->
        {:ok, entries}
    end
  end

  @impl true
  def init(state), do: {:ok, state}
end
