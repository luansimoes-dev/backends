defmodule ShogiWeb.ProfileLive do
  use ShogiWeb, :live_view

  alias Shogi.Games

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    {:ok,
     socket
     |> assign(:stats, Games.user_game_stats(user.id))
     |> assign(:games, Games.list_user_games(user.id))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="profile-page">
      <section class="card profile-summary">
        <p class="eyebrow">Perfil</p>
        <h1><%= @current_user.username %></h1>
        <p class="muted">Rating atual: <strong><%= @current_user.rating %></strong></p>

        <dl class="info-grid profile-stats">
          <div>
            <dt>Total de partidas</dt>
            <dd><%= @stats.total %></dd>
          </div>
          <div>
            <dt>Vitórias</dt>
            <dd><%= @stats.wins %></dd>
          </div>
          <div>
            <dt>Derrotas</dt>
            <dd><%= @stats.losses %></dd>
          </div>
        </dl>
      </section>

      <section class="card profile-history">
        <div class="profile-history-header">
          <div>
            <p class="eyebrow">Histórico</p>
            <h2>Últimas partidas</h2>
          </div>
        </div>

        <%= if @games == [] do %>
          <p class="muted">Nenhuma partida associada a esta conta ainda.</p>
        <% else %>
          <div class="profile-game-list">
            <article :for={player <- @games} class="profile-game-row">
              <div>
                <strong><%= result_label(player.result) %> vs <%= opponent_label(player) %></strong>
                <span class={["profile-result", result_class(player.result)]}>
                  <%= side_label(player.side) %>
                </span>
              </div>

              <div class="profile-game-meta">
                <span><%= rating_change_label(player) %></span>
                <span><%= rating_range_label(player) %></span>
                <span>Motivo: <%= reason_label(player.game.result_reason) %></span>
                <span>Tempo: <%= time_control_label(player.game.time_control) %></span>
                <span>Data: <%= date_label(player.game.inserted_at) %></span>
              </div>

              <.link href={~p"/game/#{player.game.game_id}/replay"} class="btn secondary">
                Ver replay
              </.link>
            </article>
          </div>
        <% end %>
      </section>
    </div>
    """
  end

  defp opponent_label(player) do
    case Enum.find(player.game.players, &(&1.side != player.side)) do
      %{display_name: display_name} when is_binary(display_name) and display_name != "" ->
        display_name

      %{is_bot: true} ->
        "Bot Aleatório"

      %{user_id: user_id} when is_integer(user_id) ->
        "usuário ##{user_id}"

      %{player_id: player_id} when is_binary(player_id) ->
        "Convidado"

      _opponent ->
        "oponente"
    end
  end

  defp rating_change_label(%{rating_change: nil}), do: "sem rating"

  defp rating_change_label(%{rating_change: change}) when change > 0 do
    "+#{change}"
  end

  defp rating_change_label(%{rating_change: change}), do: Integer.to_string(change)

  defp rating_range_label(%{rating_before: before_rating, rating_after: after_rating})
       when is_integer(before_rating) and is_integer(after_rating) do
    "#{before_rating} → #{after_rating}"
  end

  defp rating_range_label(_player), do: "sem rating"

  defp side_label("sente"), do: "Sente"
  defp side_label("gote"), do: "Gote"
  defp side_label(side), do: side || "-"

  defp result_label("win"), do: "Vitória"
  defp result_label("loss"), do: "Derrota"
  defp result_label(_result), do: "Em andamento"

  defp result_class("win"), do: "win"
  defp result_class("loss"), do: "loss"
  defp result_class(_result), do: "pending"

  defp reason_label("checkmate"), do: "Xeque-mate"
  defp reason_label("resignation"), do: "Desistência"
  defp reason_label("timeout"), do: "Tempo"
  defp reason_label(_reason), do: "-"

  defp time_control_label(%{"label" => label}) when is_binary(label), do: label
  defp time_control_label(%{label: label}) when is_binary(label), do: label
  defp time_control_label(_time_control), do: "-"

  defp date_label(nil), do: "-"

  defp date_label(%NaiveDateTime{} = datetime) do
    Calendar.strftime(datetime, "%d/%m/%Y %H:%M")
  end

  defp date_label(%DateTime{} = datetime) do
    Calendar.strftime(datetime, "%d/%m/%Y %H:%M")
  end
end
