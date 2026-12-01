defmodule ShogiHeadless.MixProject do
  use Mix.Project

  def project do
    [
      app: :shogi_headless,
      version: "0.1.0",
      elixir: ">= 1.14.0",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      elixirc_paths: ["lib"]
    ]
  end

  def application do
    [mod: {Shogi.Application, []}, extra_applications: [:logger, :telemetry, :crypto]]
  end

  defp deps do
    [
      {:ecto_sql, "~> 3.12"},
      {:postgrex, ">= 0.0.0"},
      {:jason, "~> 1.4"},
      {:protobuf, "~> 0.13"},
      {:grpc, "~> 0.9"},
      {:telemetry, "~> 1.3"},
      {:telemetry_poller, "~> 1.1"},
      {:libcluster, "~> 3.4"},
      {:horde, "~> 0.9"}
    ]
  end
end
