defmodule Shogi.Telemetry do
  @moduledoc "Eventos base do backend headless."
  def execute(event, measurements, metadata \\ %{}), do: :telemetry.execute([:shogi | event], measurements, metadata)
  def span(event, metadata, fun) do
    start = System.monotonic_time()
    result = fun.()
    execute(event, %{duration: System.monotonic_time() - start}, metadata)
    result
  end
end
