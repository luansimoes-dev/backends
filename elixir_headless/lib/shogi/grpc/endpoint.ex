defmodule Shogi.Grpc.Endpoint do
  use GRPC.Endpoint
  run Shogi.Grpc.Server
end
