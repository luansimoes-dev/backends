defmodule Shogi.Grpc.Supervisor do
  use Supervisor

  def start_link(opts \\ []), do: Supervisor.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(opts) do
    port = Keyword.get(opts, :port, String.to_integer(System.get_env("GRPC_PORT", "50051")))
    children = [{GRPC.Server.Supervisor, endpoint: Shogi.Grpc.Endpoint, port: port, start_server: true}]
    Supervisor.init(children, strategy: :one_for_one)
  end
end
