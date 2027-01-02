defmodule ArgusWeb.SliderCellLive do
  use Phoenix.LiveComponent
  import ArgusWeb.StewardComponents
  alias ArgusWeb.ApplianceControls, as: Controls

  def update(assigns, socket) do
    read = Controls.command(assigns.cell, "value")
    report = Map.get(assigns.reports, read.id)

    {:ok, Controls.update_cell(socket, assigns, report, Controls.report_value(report))}
  end

  def handle_event("adjust_level", %{"direction" => direction}, socket)
      when direction in ["up", "down"] do
    current = Controls.effective_value(socket.assigns.reported, socket.assigns.requested)

    if is_number(current) do
      increment = Argus.Settings.get().slider_increment
      step = if direction == "up", do: increment, else: -increment
      level = current |> Kernel.+(step) |> max(0) |> min(100)
      command = Controls.command(socket.assigns.cell, "set_value")
      {:noreply, Controls.request(socket, command, level, level)}
    else
      {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  def render(assigns) do
    write = Controls.command(assigns.cell, "set_value")

    assigns =
      assign(assigns,
        label: Controls.label(write),
        icon: slider_icon(write.name),
        effective: Controls.effective_value(assigns.reported, assigns.requested)
      )

    ~H"""
    <div id={"slider-cell-#{@cell.id}"} class="volume-section">
      <div class="volume-heading">
        <span class="control-title"><.glyph :if={@icon} name={@icon}/> {@label}</span>
        <strong>{if is_number(@effective), do: "#{@effective}%", else: "—"}</strong>
      </div>
      <div class="volume-row">
        <button
          type="button"
          class="volume-button"
          aria-label={"Decrease #{@label}"}
          phx-click="adjust_level"
          phx-value-direction="down"
          phx-target={@myself}
          disabled={not is_number(@effective)}>
          <.glyph name="minus"/>
        </button>
        <div
          class="volume-meter"
          role="meter"
          aria-label={@label}
          aria-valuemin="0"
          aria-valuemax="100"
          aria-valuenow={if is_number(@effective), do: @effective}
          aria-valuetext={if is_number(@effective), do: "#{@effective} percent", else: "Unknown"}>
          <span style={"width: #{if is_number(@effective), do: @effective, else: 0}%"}></span>
        </div>
        <button
          type="button"
          class="volume-button"
          aria-label={"Increase #{@label}"}
          phx-click="adjust_level"
          phx-value-direction="up"
          phx-target={@myself}
          disabled={not is_number(@effective)}>
          <.glyph name="plus"/>
        </button>
      </div>
      <p class="control-caption">{cond do
        @requested != nil -> "Requested · Awaiting device report"
        is_number(@reported) -> "Last reported #{@label}"
        true -> "Waiting for a device reading"
      end}</p>
      <p :if={@notice} class="control-caption" role="status">{@notice}</p>
    </div>
    """
  end

  defp slider_icon(name) do
    name = String.downcase(name)

    cond do
      String.contains?(name, ["brightness", "light", "dim"]) -> "light"
      String.contains?(name, ["volume", "audio", "sound"]) -> "audio"
      String.contains?(name, ["fan", "speed"]) -> "fan"
      true -> nil
    end
  end
end
