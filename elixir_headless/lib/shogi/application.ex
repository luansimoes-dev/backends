defmodule Shogi.Application do
  use Application
  def start(_type, _args) do
    children = [Shogi.Repo, {Registry, keys: :unique, name: Shogi.GameRegistry},
      {DynamicSupervisor, strategy: :one_for_one, name: Shogi.GameSupervisor},
      {DynamicSupervisor, strategy: :one_for_one, name: GRPC.Client.Supervisor},
      Shogi.Game.Router,
      Shogi.Grpc.Supervisor, {Task, fn -> Shogi.VMMetrics.loop() end}]
    Supervisor.start_link(children, strategy: :one_for_one, name: Shogi.Supervisor)
  end
end

defmodule Shogi.VMMetrics do
  def loop do
    :telemetry.execute([:shogi, :vm], %{memory: :erlang.memory(:total), gc_count: :erlang.statistics(:garbage_collection) |> elem(0)}, %{})
    Process.sleep(10_000)
    loop()
  end
end
