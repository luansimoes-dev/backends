defmodule ShogiWeb.ConnCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      @endpoint ShogiWeb.Endpoint

      import Phoenix.ConnTest
      import Phoenix.LiveViewTest
      import Plug.Conn
      import ShogiWeb.ConnCase

      use Phoenix.VerifiedRoutes,
        endpoint: ShogiWeb.Endpoint,
        router: ShogiWeb.Router,
        statics: ShogiWeb.static_paths()
    end
  end

  setup _tags do
    Shogi.DataCase.truncate_tables()
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end

  @doc """
  Setup helper that registers and logs in users.

      setup :register_and_log_in_user

  It stores an updated connection and a registered user in the
  test context.
  """
  def register_and_log_in_user(%{conn: conn}) do
    user = Shogi.AccountsFixtures.user_fixture()
    %{conn: log_in_user(conn, user), user: user}
  end

  @doc """
  Logs the given `user` into the `conn`.

  It returns an updated `conn`.
  """
  def log_in_user(conn, user) do
    token = Shogi.Accounts.generate_user_session_token(user)

    conn
    |> Phoenix.ConnTest.init_test_session(%{})
    |> Plug.Conn.put_session(:user_token, token)
  end
end
