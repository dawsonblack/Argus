defmodule ArgusWeb.ApplianceSwitchSliderLive do
  use Phoenix.LiveComponent

  alias Argus.DeviceCommunication.CommandPipeline
  alias ArgusWeb.ApplianceControls

  defdelegate update(assigns, socket), to: ApplianceControls

  def handle_event("adjust_volume", %{"direction" => direction}, socket)
      when direction in ["up", "down"] and is_integer(socket.assigns.volume) do
    step = if direction == "up", do: 5, else: -5
    volume = socket.assigns.volume + step
    volume = volume |> max(0) |> min(100)

    CommandPipeline.write_payload(socket.assigns.appliance, "volume", "write", volume)
    |> CommandPipeline.send_command_to_device()

    {:noreply, assign(socket, :volume, volume)}
  end

  def handle_event("adjust_volume", _params, socket), do: {:noreply, socket}

  def handle_event("toggle_power", params, socket) do
    ApplianceControls.handle_event("toggle_power", params, socket)
  end

  def render(assigns) do
    ~H"""
    <article
      id={"appliance-#{@appliance.slug}"}
      class={["dashboard-card dashboard-device", @power == "on" && "is-on"]}
    >
      <ApplianceControls.power_controls appliance={@appliance} power={@power} myself={@myself} />
      <div class="device-level">
        <div class="device-level-label">
          <label for={"#{@appliance.slug}-volume"}>Volume</label>
          <span>{if is_integer(@volume), do: "#{@volume}%", else: "Waiting for level"}</span>
        </div>
        <progress id={"#{@appliance.slug}-volume"} max="100" value={@volume}></progress>
        <div class="device-level-actions">
          <button
            :for={
              {direction, sign, label, limit} <- [
                {"down", "−", "Decrease volume", 0},
                {"up", "+", "Increase volume", 100}
              ]
            }
            type="button"
            phx-click="adjust_volume"
            phx-value-direction={direction}
            phx-target={@myself}
            aria-label={label <> " for " <> @appliance.name}
            disabled={is_nil(@volume) or @volume == limit}
          >
            {sign}
          </button>
        </div>
      </div>
    </article>
    """
  end
end
