defmodule Shogi.Game.Router do
  use GenServer
  alias Shogi.Game.Server

  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  def ensure(id, opts \\ []) do
    case Registry.lookup(Shogi.GameRegistry, id) do
      [{pid, _}] -> {:ok, pid}
      [] ->
        case Shogi.Persistence.load(id) do
          :not_found -> if Keyword.get(opts, :create, false), do: start(id, opts), else: {:error, :game_not_found}
          {:ok, state} -> start(id, Keyword.put(opts, :state, state))
        end
    end
  end

  def call(id, message), do: (with {:ok, _pid} <- ensure(id), do: Server.command(id, message))

  defp start(id, opts) do
    spec = {Server, Keyword.merge([game_id: id], opts)}
    case DynamicSupervisor.start_child(Shogi.GameSupervisor, spec) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, pid}} -> {:ok, pid}
      error -> error
    end
  end

  @impl true
  def init(state), do: {:ok, state}
end
