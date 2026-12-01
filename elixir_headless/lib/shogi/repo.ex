defmodule Shogi.Repo do
  use Ecto.Repo, otp_app: :shogi_headless, adapter: Ecto.Adapters.Postgres
end
