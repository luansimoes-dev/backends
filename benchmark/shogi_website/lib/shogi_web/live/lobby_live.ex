defmodule ShogiWeb.LobbyLive do
  use ShogiWeb, :live_view

  alias Shogi.Game.{Server, TimeControl}
  alias Shogi.Games

  @impl true
  def mount(_params, session, socket) do
    {:ok,
     socket
     |> assign(:player_id, session_player_id(session))
     |> assign(:time_controls, TimeControl.all())
     |> assign(:selected_online_time_control, TimeControl.default_id())
     |> assign(:selected_private_time_control, TimeControl.default_id())
     |> assign(:selected_bot_time_control, TimeControl.default_id())
     |> assign(:join_code, "")
     |> assign(:error, nil)
     |> assign_dashboard()}
  end

  @impl true
  def handle_event("select_online_time_control", %{"time-control" => time_control_id}, socket) do
    {:noreply, select_time_control(socket, :selected_online_time_control, time_control_id)}
  end

  def handle_event("select_private_time_control", %{"time-control" => time_control_id}, socket) do
    {:noreply, select_time_control(socket, :selected_private_time_control, time_control_id)}
  end

  def handle_event("select_bot_time_control", %{"time-control" => time_control_id}, socket) do
    {:noreply, select_time_control(socket, :selected_bot_time_control, time_control_id)}
  end

  def handle_event("find_match", _params, socket) do
    time_control_id = socket.assigns.selected_online_time_control

    case TimeControl.fetch(time_control_id) do
      {:ok, _time_control} ->
        {:noreply, push_navigate(socket, to: ~p"/play?tc=#{time_control_id}")}

      {:error, reason} ->
        {:noreply, assign(socket, :error, error_text(reason))}
    end
  end

  def handle_event("create_private_game", _params, socket) do
    time_control_id = socket.assigns.selected_private_time_control

    with {:ok, time_control} <- TimeControl.fetch(time_control_id) do
      game_id = new_game_id()
      start_private_game(game_id, time_control)
      {:noreply, push_navigate(socket, to: ~p"/game/#{game_id}")}
    else
      {:error, reason} ->
        {:noreply, assign(socket, :error, error_text(reason))}
    end
  end

  def handle_event("create_bot_game", _params, socket) do
    time_control_id = socket.assigns.selected_bot_time_control

    with player_id when is_binary(player_id) <- socket.assigns.player_id,
         {:ok, time_control} <- TimeControl.fetch(time_control_id) do
      game_id = new_game_id()
      start_private_game(game_id, time_control)

      {:ok, :waiting} =
        Server.join(game_id, player_id, :sente, current_user_id(socket),
          display_name: current_display_name(socket)
        )

      {:ok, :playing} = Server.join_bot(game_id, :gote, :random)
      {:noreply, push_navigate(socket, to: ~p"/game/#{game_id}")}
    else
      nil -> {:noreply, assign(socket, :error, "Nao foi possivel identificar sua sessao.")}
      {:error, reason} -> {:noreply, assign(socket, :error, error_text(reason))}
    end
  end

  def handle_event("update_join_code", %{"join" => %{"code" => code}}, socket) do
    {:noreply, assign(socket, :join_code, code)}
  end

  def handle_event("join_private_game", %{"join" => %{"code" => code}}, socket) do
    join_private_game(socket, code)
  end

  def handle_event("join_private_game", _params, socket) do
    join_private_game(socket, socket.assigns.join_code)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="home-page">
      <section class="home-hero dashboard-hero">
        <div>
          <p class="eyebrow">Arena online</p>
          <h1 class="home-title">Shogi Online</h1>
          <p class="home-subtitle">Jogue online, treine contra bots e acompanhe sua evolução.</p>
          <%= if assigns[:current_user] do %>
            <p class="welcome-back">Bem-vindo de volta, <strong><%= @current_user.username %></strong>!</p>
          <% end %>
        </div>
      </section>

      <section class="home-dashboard-grid">
        <article class="card play-card primary-play-card">
          <div>
            <p class="eyebrow">Jogar online</p>
            <h2>Encontre um adversário</h2>
            <p class="muted">Entre na fila com o ritmo escolhido e comece uma partida ranqueada quando houver pareamento.</p>
          </div>

          <div class="time-control-grid compact" aria-label="Tempo para jogar online">
            <%= for time_control <- @time_controls do %>
              <button
                type="button"
                class={[
                  "time-control-option",
                  @selected_online_time_control == time_control.id && "selected"
                ]}
                phx-click="select_online_time_control"
                phx-value-time-control={time_control.id}
              >
                <strong><%= time_control.label %></strong>
                <span><%= time_control.initial_seconds |> div(60) %> min</span>
              </button>
            <% end %>
          </div>

          <button type="button" class="primary-button hero-action" phx-click="find_match">
            Procurar adversário
          </button>
        </article>

        <aside class="home-side-stack">
          <article class="card progress-card">
            <%= if assigns[:current_user] do %>
              <p class="eyebrow">Seu progresso</p>
              <div class="rating-highlight"><%= @current_user.rating %></div>
              <dl class="progress-stats">
                <div><dt>Partidas</dt><dd><%= @home_stats.total %></dd></div>
                <div><dt>Vitórias</dt><dd><%= @home_stats.wins %></dd></div>
                <div><dt>Derrotas</dt><dd><%= @home_stats.losses %></dd></div>
              </dl>
            <% else %>
              <p class="eyebrow">Seu progresso</p>
              <h2>Crie uma conta</h2>
              <p class="muted">Acompanhe seu rating, histórico e evolução partida a partida.</p>
              <.link navigate={~p"/users/register"} class="secondary-button">Criar conta</.link>
            <% end %>
          </article>

          <article class="card recent-games-card">
            <p class="eyebrow">Últimas partidas</p>
            <%= cond do %>
              <% is_nil(assigns[:current_user]) -> %>
                <p class="muted">Entre para ver seu histórico.</p>
              <% @recent_games == [] -> %>
                <p class="muted">Você ainda não jogou partidas.</p>
              <% true -> %>
                <div class="recent-game-list">
                  <div :for={player <- @recent_games} class="recent-game-row">
                    <div>
                      <strong><%= result_label(player.result) %> vs <%= opponent_label(player) %></strong>
                      <span><%= rating_change_label(player) %> · <%= time_control_label(player.game.time_control) %></span>
                    </div>
                    <.link navigate={~p"/game/#{player.game.game_id}/replay"}>Replay</.link>
                  </div>
                </div>
            <% end %>
          </article>
        </aside>
      </section>

      <section class="home-secondary-grid">
        <article class="card play-card secondary-play-card" id="bots">
          <div>
            <p class="eyebrow">Bots</p>
            <h2>Jogar contra bot</h2>
            <p class="muted">Treine contra um bot aleatório.</p>
          </div>

          <div class="time-control-grid compact" aria-label="Tempo para jogar contra bot">
            <%= for time_control <- @time_controls do %>
              <button
                type="button"
                class={[
                  "time-control-option",
                  @selected_bot_time_control == time_control.id && "selected"
                ]}
                phx-click="select_bot_time_control"
                phx-value-time-control={time_control.id}
              >
                <strong><%= time_control.label %></strong>
                <span><%= time_control.initial_seconds |> div(60) %> min</span>
              </button>
            <% end %>
          </div>

          <button type="button" class="primary-button" phx-click="create_bot_game">
            Iniciar contra bot
          </button>
        </article>

        <article class="card play-card secondary-play-card">
          <div>
            <p class="eyebrow">Partida privada</p>
            <h2>Criar link</h2>
            <p class="muted">Crie uma sala e compartilhe o link com outro jogador.</p>
          </div>

          <div class="time-control-grid compact" aria-label="Tempo para partida privada">
            <%= for time_control <- @time_controls do %>
              <button
                type="button"
                class={[
                  "time-control-option",
                  @selected_private_time_control == time_control.id && "selected"
                ]}
                phx-click="select_private_time_control"
                phx-value-time-control={time_control.id}
              >
                <strong><%= time_control.label %></strong>
                <span><%= time_control.initial_seconds |> div(60) %> min</span>
              </button>
            <% end %>
          </div>

          <button type="button" class="secondary-button" phx-click="create_private_game">
            Criar link
          </button>
        </article>

        <article class="card play-card join-card secondary-play-card">
          <div>
            <p class="eyebrow">Entrar</p>
            <h2>Partida privada</h2>
            <p class="muted">Cole o código da partida ou uma URL completa.</p>
          </div>

          <.form for={%{}} as={:join} phx-change="update_join_code" phx-submit="join_private_game" class="join-private-form">
            <input
              type="text"
              name="join[code]"
              value={@join_code}
              placeholder="codigo ou /game/abc123"
              autocomplete="off"
            />

            <button type="submit" class="primary-button">Entrar</button>
          </.form>
        </article>

        <article class="card learn-card" id="learn">
          <p class="eyebrow">Aprender Shogi</p>
          <h2>Comece pelo essencial</h2>
          <div class="learn-links">
            <a href="#learn">Como as peças se movem</a>
            <a href="#learn">Regras básicas</a>
            <a href="#learn">Drops</a>
            <a href="#learn">Promoção</a>
          </div>
        </article>
      </section>

      <%= if @error do %>
        <div class="error-message home-error" role="alert"><%= @error %></div>
      <% end %>
    </div>
    """
  end

  defp assign_dashboard(%{assigns: %{current_user: %{id: user_id}}} = socket) do
    socket
    |> assign(:home_stats, Games.user_game_stats(user_id))
    |> assign(:recent_games, Games.list_user_games(user_id, 5))
  end

  defp assign_dashboard(socket) do
    socket
    |> assign(:home_stats, %{total: 0, wins: 0, losses: 0})
    |> assign(:recent_games, [])
  end

  defp opponent_label(player) do
    case Enum.find(player.game.players, &(&1.side != player.side)) do
      %{display_name: display_name} when is_binary(display_name) and display_name != "" ->
        display_name

      %{is_bot: true} ->
        "Bot Aleatório"

      %{player_id: player_id} when is_binary(player_id) ->
        "Convidado"

      _opponent ->
        "oponente"
    end
  end

  defp result_label("win"), do: "Vitória"
  defp result_label("loss"), do: "Derrota"
  defp result_label(_result), do: "Em andamento"

  defp rating_change_label(%{rating_change: nil}), do: "sem rating"
  defp rating_change_label(%{rating_change: change}) when change > 0, do: "+#{change}"
  defp rating_change_label(%{rating_change: change}), do: Integer.to_string(change)

  defp time_control_label(%{"label" => label}) when is_binary(label), do: label
  defp time_control_label(%{label: label}) when is_binary(label), do: label
  defp time_control_label(_time_control), do: "-"

  defp select_time_control(socket, assign_name, time_control_id) do
    case TimeControl.fetch(time_control_id) do
      {:ok, _time_control} ->
        socket
        |> assign(assign_name, time_control_id)
        |> assign(:error, nil)

      {:error, reason} ->
        assign(socket, :error, error_text(reason))
    end
  end

  defp join_private_game(socket, code) do
    case extract_game_id(code) do
      {:ok, game_id} ->
        {:noreply, push_navigate(socket, to: ~p"/game/#{game_id}")}

      {:error, reason} ->
        {:noreply, assign(socket, :error, error_text(reason))}
    end
  end

  defp extract_game_id(code) when is_binary(code) do
    code = String.trim(code)

    game_id =
      case URI.parse(code) do
        %URI{path: "/game/" <> id} ->
          id

        %URI{path: path} when is_binary(path) ->
          path |> String.trim_leading("/") |> strip_game_prefix()

        _ ->
          code
      end

    game_id = game_id |> String.split(["?", "#"], parts: 2) |> List.first() |> String.trim()

    if valid_game_id?(game_id), do: {:ok, game_id}, else: {:error, :invalid_game_id}
  end

  defp extract_game_id(_code), do: {:error, :invalid_game_id}

  defp strip_game_prefix("game/" <> id), do: id
  defp strip_game_prefix(id), do: id

  defp valid_game_id?(game_id) do
    String.match?(game_id, ~r/^[A-Za-z0-9_-]{3,80}$/)
  end

  defp current_user_id(%{assigns: %{current_user: %{id: id}}}), do: id
  defp current_user_id(_socket), do: nil

  defp current_display_name(%{assigns: %{current_user: %{username: username}}})
       when is_binary(username) and username != "",
       do: username

  defp current_display_name(_socket), do: "Convidado"

  defp start_private_game(game_id, time_control) do
    child_spec = {Server, game_id: game_id, time_control: time_control}

    case DynamicSupervisor.start_child(Shogi.Game.Supervisor, child_spec) do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
    end
  end

  defp session_player_id(%{"player_id" => player_id}), do: player_id
  defp session_player_id(%{player_id: player_id}), do: player_id
  defp session_player_id(_session), do: nil

  defp new_game_id do
    8
    |> :crypto.strong_rand_bytes()
    |> Base.url_encode64(padding: false)
  end

  defp error_text(:invalid_time_control), do: "Escolha um ritmo de tempo valido."
  defp error_text(:invalid_game_id), do: "Informe um codigo ou link de partida valido."
  defp error_text(reason), do: "Nao foi possivel continuar: #{inspect(reason)}"
end
