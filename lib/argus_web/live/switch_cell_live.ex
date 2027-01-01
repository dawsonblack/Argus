defmodule ArgusWeb.SwitchCellLive do
  use Phoenix.LiveComponent
  alias ArgusWeb.ApplianceControls, as: Controls

  def update(assigns, socket) do
    read = Controls.command(assigns.cell, "activation_state")
    report = Map.get(assigns.reports, read.id)
    value = activation_state(assigns.cell, Controls.report_value(report))

    {:ok, Controls.update_cell(socket, assigns, report, value)}
  end

  def handle_event("set_switch", %{"role" => role}, socket)
      when role in ["activate", "deactivate"] do
    command = Controls.command(socket.assigns.cell, role)
    {:noreply, Controls.request(socket, command, nil, role == "activate")}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  def render(assigns) do
    assigns =
      assign(assigns,
        read: Controls.command(assigns.cell, "activation_state"),
        active: Controls.command(assigns.cell, "activate"),
        inactive: Controls.command(assigns.cell, "deactivate"),
        selected: Controls.effective_value(assigns.reported, assigns.requested)
      )

    ~H"""
    <div id={"switch-cell-#{@cell.id}"} class={["device-controls", @reported === true && "cell-active"]}>
      <div>
        <span class="control-title">{Controls.label(@read)}</span>
        <p class="control-caption">
          {if is_nil(@reported), do: "Unknown · No device report yet", else: "Last reported: #{state_label(@reported, @active, @inactive)}"}
        </p>
        <span :if={not is_nil(@requested)} class="device-state state-pending">
          <span class="state-dot"></span>{state_label(@requested, @active, @inactive)} requested
        </span>
      </div>
      <div class="power-options" role="group" aria-label={Controls.label(@read)}>
        <button
          :for={{command, value} <- [{@inactive, false}, {@active, true}]}
          type="button"
          phx-click="set_switch"
          phx-value-role={command.role}
          phx-target={@myself}
          class={["power-option", @selected === value && "chosen", @requested === value && "unconfirmed"]}
          aria-pressed={to_string(@selected === value)}>
          {Controls.label(command)}
        </button>
      </div>
      <p :if={@notice} class="control-caption" role="status">{@notice}</p>
    </div>
    """
  end

  # The read pipeline may return a binary state or the configured command name.
  defp activation_state(cell, value) do
    activate = Controls.command(cell, "activate").name
    deactivate = Controls.command(cell, "deactivate").name

    cond do
      value in [true, 1, "active", activate] -> true
      value in [false, 0, "inactive", deactivate] -> false
      true -> nil
    end
  end

  defp state_label(true, active, _inactive), do: Controls.label(active)
  defp state_label(false, _active, inactive), do: Controls.label(inactive)
end
