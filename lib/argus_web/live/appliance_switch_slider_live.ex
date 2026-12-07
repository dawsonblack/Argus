defmodule ArgusWeb.ApplianceSwitchSliderLive do
  use Phoenix.LiveComponent

  alias Argus.DeviceCommunication.CommandPipeline
  alias ArgusWeb.ApplianceControls

  defdelegate update(assigns, socket), to: ApplianceControls

  def handle_event("set_volume", %{"value" => value}, socket) do
    int_val = String.to_integer(value)

    CommandPipeline.write_payload(socket.assigns.appliance, "volume", "write", int_val)
    |> CommandPipeline.send_command_to_device()

    {:noreply, assign(socket, :volume, int_val)}
  end

  def handle_event("set_volume", _params, socket), do: {:noreply, socket}

  def handle_event("toggle_power", params, socket) do
    ApplianceControls.handle_event("toggle_power", params, socket)
  end

  def render(assigns) do
    ~H"""
    <div
      id={"appliance-#{@appliance.slug}"}
      class={"item-card appliance #{if @power == "on", do: "on", else: ""}"}
    >
      <ApplianceControls.power_controls appliance={@appliance} power={@power} myself={@myself} />
      <div id="#{@appliance.slug}-volume-stack" class="volume-stack" phx-hook="VolumeHover">
        <div class="volume-bar-wrapper">
          <div class="volume-bar-fill" style={"height: #{@volume || 0}%"}></div>
        </div>

        <div class="volume-controls">
          <div
            id="#{@appliance.slug}-volume-up"
            class="volume-button plus"
            phx-click="set_volume"
            phx-value-value={if @volume, do: min(@volume + 5, 100), else: nil}
            phx-target={@myself}
            phx-hook="RepeatClick"
          >
            <svg
              xmlns="http://www.w3.org/2000/svg"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
            >
              <line x1="12" y1="5" x2="12" y2="19" />
              <line x1="5" y1="12" x2="19" y2="12" />
            </svg>
          </div>

          <div
            id="#{@appliance.slug}-volume-down"
            class="volume-button minus"
            phx-click="set_volume"
            phx-value-value={if @volume, do: max(@volume - 5, 0), else: nil}
            phx-target={@myself}
            phx-hook="RepeatClick"
          >
            <svg
              xmlns="http://www.w3.org/2000/svg"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
            >
              <line x1="5" y1="12" x2="19" y2="12" />
            </svg>
          </div>
        </div>
      </div>
    </div>
    """
  end
end
