defmodule ArgusWeb.ApplianceSwitchSliderLive do
  use Phoenix.LiveComponent
  import ArgusWeb.StewardComponents
  alias Argus.DeviceCommunication.CommandPipeline
  alias ArgusWeb.ApplianceControls

  defdelegate update(assigns, socket), to: ApplianceControls

  defp level_property(appliance) do
    if ApplianceControls.has_command?(appliance.appliance_commands, "brightness"),
      do: "brightness",
      else: "volume"
  end

  def handle_event("adjust_level", %{"direction" => direction}, socket) when direction in ["up", "down"] do
    appliance = socket.assigns.appliance
    property = level_property(appliance)
    current = ApplianceControls.effective_value(socket, property)

    if is_integer(current) and ApplianceControls.has_command?(appliance.appliance_commands, property) do
      step = if direction == "up", do: 5, else: -5
      level = current |> Kernel.+(step) |> max(0) |> min(100)

      CommandPipeline.write_payload(appliance, property, "write", level)
      |> CommandPipeline.send_command_to_device()

      {:noreply, ApplianceControls.request_property(socket, property, level)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("adjust_level", _params, socket), do: {:noreply, socket}
  def handle_event(event, params, socket), do: ApplianceControls.handle_event(event, params, socket)

  def render(assigns) do
    property = level_property(assigns.appliance)

    assigns =
      assign(assigns,
        property: property,
        label: String.capitalize(property),
        icon: if(property == "brightness", do: "light", else: "audio"),
        power: Map.get(assigns.reported, "power"),
        requested_power: Map.get(assigns.requested, "power"),
        level: Map.get(assigns.reported, property),
        requested_level: Map.get(assigns.requested, property)
      )

    ~H"""
    <article id={"appliance-#{@appliance.slug}"} class={["appliance-card", @power == "on" && "appliance-on"]}>
      <ApplianceControls.power_controls appliance={@appliance} power={@power} requested_power={@requested_power} myself={@myself}/>
      <div class="volume-section">
        <div class="volume-heading">
          <span class="control-title"><.glyph name={@icon}/> {@label}</span>
          <strong>{if is_integer(@requested_level || @level), do: "#{@requested_level || @level}%", else: "—"}</strong>
        </div>

        <div class="volume-row">
          <button
            type="button"
            class="volume-button"
            aria-label={"Decrease #{@property}"}
            phx-click="adjust_level"
            phx-value-direction="down"
            phx-target={@myself}
            disabled={not is_integer(@requested_level || @level) or not ApplianceControls.has_command?(@appliance.appliance_commands, @property)}>
            <.glyph name="minus"/>
          </button>

          <div
            class="volume-meter"
            role="meter"
            aria-label={@label}
            aria-valuemin="0"
            aria-valuemax="100"
            aria-valuenow={@requested_level || @level}
            aria-valuetext={if is_integer(@requested_level || @level), do: "#{@requested_level || @level} percent", else: "Unknown"}>
            <span style={"width: #{@requested_level || @level || 0}%"}></span>
          </div>

          <button
            type="button"
            class="volume-button"
            aria-label={"Increase #{@property}"}
            phx-click="adjust_level"
            phx-value-direction="up"
            phx-target={@myself}
            disabled={not is_integer(@requested_level || @level) or not ApplianceControls.has_command?(@appliance.appliance_commands, @property)}>
            <.glyph name="plus"/>
          </button>
        </div>

        <p class="control-caption">{cond do
          @requested_level != nil -> "Requested · Awaiting device report"
          is_integer(@level) -> "Last reported #{@property}"
          true -> "Waiting for a #{@property} reading"
        end}</p>
      </div>
    </article>
    """
  end
end
