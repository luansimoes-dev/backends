defmodule Shogi.Games do
  @moduledoc "Persistência transacional isolada; o servidor confirma somente após este callback."
  def transaction(fun), do: Shogi.Repo.transaction(fun)
end
