defmodule Shogi.Grpc.Server do
  @moduledoc "Adaptador GRPC fino para as mensagens geradas do contrato."
  use GRPC.Server, service: Shogi.V1.ShogiService.Service
  alias Shogi.Grpc.Service, as: Handler
  def create_game(req, _stream), do: Handler.create_game(req) |> Shogi.Grpc.Mapper.game_response()
  def join_game(req, _stream), do: Handler.join_game(req) |> Shogi.Grpc.Mapper.game_response()
  def get_state(req, _stream), do: Handler.get_state(req) |> Shogi.Grpc.Mapper.game_response()
  def move(req, _stream), do: Handler.move(req) |> Shogi.Grpc.Mapper.game_response()
  def drop(req, _stream), do: Handler.drop(req) |> Shogi.Grpc.Mapper.game_response()
  def resign(req, _stream), do: Handler.resign(req) |> Shogi.Grpc.Mapper.game_response()
  def get_history(req, _stream), do: Handler.get_history(req) |> Shogi.Grpc.Mapper.history_response()
  def reconnect(req, _stream), do: Handler.reconnect(req) |> Shogi.Grpc.Mapper.game_response()
  def ping(req, _stream), do: Handler.ping(req) |> Shogi.Grpc.Mapper.ping_response()
end
