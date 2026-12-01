defmodule ShogiWeb.Layouts do
  use ShogiWeb, :html

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="csrf-token" content={get_csrf_token()} />
        <meta name="viewport" content="width=device-width, initial-scale=1" />

        <title>Shogi</title>

        <script>
          (() => {
            const theme = localStorage.getItem("shogi-theme") || "light";
            document.documentElement.dataset.theme = theme === "dark" ? "dark" : "light";
          })();
        </script>

        <link phx-track-static rel="stylesheet" href={~p"/assets/app.css"} />
        <script defer phx-track-static type="text/javascript" src={~p"/assets/app.js"}>
        </script>
      </head>

      <body>
        <%= @inner_content %>
      </body>
    </html>
    """
  end

  def app(assigns) do
    ~H"""
    <main class="app-shell">
      <aside class="app-sidebar" aria-label="Main navigation">
        <.link navigate={~p"/"} class="sidebar-brand">SHOGI</.link>

        <nav class="sidebar-nav">
          <.link navigate={~p"/play"}><span>⚔</span> Play</.link>
          <.link navigate={~p"/"}><span>🤖</span> Bots</.link>
          <a href="#learn"><span>📖</span> Learn</a>
          <.link navigate={~p"/profile"}><span>👤</span> Profile</.link>
          <.link navigate={~p"/users/settings"}><span>⚙</span> Settings</.link>
        </nav>
      </aside>

      <div class="app-frame">
        <header class="app-header">
          <div class="app-header-inner">
            <nav class="user-menu" aria-label="User menu">
              <button type="button" class="theme-toggle" data-theme-toggle aria-label="Alternar tema">🌙</button>
              <%= if assigns[:current_user] do %>
                <span class="user-avatar"><%= String.first(@current_user.username || "?") %></span>
                <span class="user-name"><%= @current_user.username %></span>
                <.link navigate={~p"/profile"}>Profile</.link>
                <.link navigate={~p"/users/settings"}>Settings</.link>
                <.link href={~p"/users/log_out"} method="delete">Log out</.link>
              <% else %>
                <.link navigate={~p"/users/register"}>Register</.link>
                <.link navigate={~p"/users/log_in"}>Log in</.link>
              <% end %>
            </nav>
          </div>
        </header>

        <section class="page">
          <div :if={Phoenix.Flash.get(@flash, :info)} class="flash info" role="status">
            <%= Phoenix.Flash.get(@flash, :info) %>
          </div>
          <div :if={Phoenix.Flash.get(@flash, :error)} class="flash error" role="alert">
            <%= Phoenix.Flash.get(@flash, :error) %>
          </div>

          <%= @inner_content %>
        </section>
      </div>
    </main>
    """
  end
end
