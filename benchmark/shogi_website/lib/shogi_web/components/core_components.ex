defmodule ShogiWeb.CoreComponents do
  use Phoenix.Component

  attr :class, :string, default: nil
  slot :inner_block, required: true
  slot :subtitle

  def header(assigns) do
    ~H"""
    <header class={["auth-header", @class]}>
      <h1><%= render_slot(@inner_block) %></h1>
      <p :if={@subtitle != []} class="muted"><%= render_slot(@subtitle) %></p>
    </header>
    """
  end

  attr :for, :any, required: true
  attr :class, :string, default: nil

  attr :rest, :global,
    include: ~w(action method phx-change phx-submit phx-trigger-action phx-update)

  slot :inner_block, required: true
  slot :actions

  def simple_form(assigns) do
    ~H"""
    <.form for={@for} class={["auth-form", @class]} {@rest}>
      <%= render_slot(@inner_block) %>
      <div :for={action <- @actions} class="auth-form-actions">
        <%= render_slot(action) %>
      </div>
    </.form>
    """
  end

  attr :field, Phoenix.HTML.FormField, required: true
  attr :type, :string, default: "text"
  attr :label, :string, default: nil
  attr :placeholder, :string, default: nil
  attr :required, :boolean, default: false
  attr :name, :string, default: nil
  attr :value, :any, default: nil
  attr :id, :string, default: nil
  attr :rest, :global

  def input(%{type: "checkbox"} = assigns) do
    assigns =
      assigns
      |> assign(:input_name, assigns.name || assigns.field.name)
      |> assign(
        :checked,
        Phoenix.HTML.Form.normalize_value("checkbox", assigns.value || assigns.field.value)
      )
      |> assign(:input_id, assigns.id || assigns.field.id)

    ~H"""
    <label class="auth-checkbox">
      <input type="hidden" name={@input_name} value="false" />
      <input
        type="checkbox"
        id={@input_id}
        name={@input_name}
        value="true"
        checked={@checked}
        {@rest}
      />
      <span><%= @label %></span>
    </label>
    <.error :for={msg <- field_errors(@field)}><%= msg %></.error>
    """
  end

  def input(assigns) do
    assigns =
      assigns
      |> assign(:input_name, assigns.name || assigns.field.name)
      |> assign(
        :input_value,
        Phoenix.HTML.Form.normalize_value(assigns.type, assigns.value || assigns.field.value)
      )
      |> assign(:input_id, assigns.id || assigns.field.id)

    ~H"""
    <div class="auth-field">
      <label :if={@label} for={@input_id}><%= @label %></label>
      <input
        type={@type}
        id={@input_id}
        name={@input_name}
        value={@input_value}
        placeholder={@placeholder}
        required={@required}
        {@rest}
      />
      <.error :for={msg <- field_errors(@field)}><%= msg %></.error>
    </div>
    """
  end

  attr :class, :string, default: nil
  attr :rest, :global, include: ~w(disabled form name value phx-disable-with)
  slot :inner_block, required: true

  def button(assigns) do
    ~H"""
    <button type="submit" class={["btn", "sente", @class]} {@rest}>
      <%= render_slot(@inner_block) %>
    </button>
    """
  end

  attr :class, :string, default: nil
  slot :inner_block, required: true

  def error(assigns) do
    ~H"""
    <p class={["auth-error", @class]}><%= render_slot(@inner_block) %></p>
    """
  end

  defp field_errors(field) do
    Enum.map(field.errors, fn {msg, opts} -> translate_error({msg, opts}) end)
  end

  defp translate_error({msg, opts}) do
    Enum.reduce(opts, msg, fn {key, value}, acc ->
      String.replace(acc, "%{#{key}}", error_value_to_string(value))
    end)
  end

  defp error_value_to_string(value) when is_binary(value), do: value
  defp error_value_to_string(value) when is_atom(value), do: Atom.to_string(value)

  defp error_value_to_string(value) when is_list(value),
    do: Enum.map_join(value, ", ", &error_value_to_string/1)

  defp error_value_to_string(value), do: to_string(value)
end
