defmodule Shogi.Application do
  use Application

  def start(_type, _args) do
    hosts =
      System.get_env("CLUSTER_HOSTS", "")
      |> String.split(",", trim: true)
      |> Enum.map(&String.to_atom/1)

    topologies =
      if hosts == [] do
        []
      else
        [shogi: [strategy: Cluster.Strategy.Epmd, config: [hosts: hosts]]]
      end

    cluster_children =
      if topologies == [] do
        []
      else
        [{Cluster.Supervisor, [topologies, [name: Shogi.ClusterSupervisor]]}]
      end

    children =
      [Shogi.Repo] ++
        cluster_children ++
        [
          {Horde.Registry, [keys: :unique, name: Shogi.GameRegistry, members: :auto]},
          {Horde.DynamicSupervisor,
           [
             name: Shogi.GameSupervisor,
             strategy: :one_for_one,
             distribution_strategy: Horde.UniformDistribution,
             members: :auto
           ]},
          {DynamicSupervisor, strategy: :one_for_one, name: GRPC.Client.Supervisor},
          Shogi.Game.Router,
          Shogi.Grpc.Supervisor,
          {Task, fn -> Shogi.VMMetrics.loop() end}
        ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Shogi.Supervisor)
  end
end

defmodule Shogi.VMMetrics do
  def loop do
    :telemetry.execute(
      [:shogi, :vm],
      %{
        memory: :erlang.memory(:total),
        gc_count: :erlang.statistics(:garbage_collection) |> elem(0)
      },
      %{}
    )

    Process.sleep(10_000)
    loop()
  end
end
