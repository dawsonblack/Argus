defmodule ArgusWeb.ApplianceSwitchSliderLive do
  use Phoenix.LiveComponent
  import ArgusWeb.StewardComponents
  alias Argus.DeviceCommunication.CommandPipeline
  alias ArgusWeb.ApplianceControls

  defdelegate update(assigns, socket), to: ApplianceControls

  def handle_event("adjust_volume", %{"direction" => direction}, socket) when direction in ["up", "down"] do
    current = ApplianceControls.effective_value(socket, "volume")
    if is_integer(current) and ApplianceControls.has_command?(socket.assigns.appliance.appliance_commands, "volume") do
      step = if direction == "up", do: 5, else: -5
      volume = current |> Kernel.+(step) |> max(0) |> min(100)
      CommandPipeline.write_payload(socket.assigns.appliance, "volume", "write", volume)
      |> CommandPipeline.send_command_to_device()
      {:noreply, ApplianceControls.request_property(socket, "volume", volume)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("adjust_volume", _params, socket), do: {:noreply, socket}
  def handle_event(event, params, socket), do: ApplianceControls.handle_event(event, params, socket)

  def render(assigns) do
    assigns =
      assign(assigns,
        power: Map.get(assigns.reported, "power"),
        requested_power: Map.get(assigns.requested, "power"),
        volume: Map.get(assigns.reported, "volume"),
        requested_volume: Map.get(assigns.requested, "volume")
      )
    ~H"""
    <article id={"appliance-#{@appliance.slug}"} class={["appliance-card", @power == "on" && "appliance-on"]}>
      <ApplianceControls.power_controls appliance={@appliance} power={@power} requested_power={@requested_power} myself={@myself}/>
      <div class="volume-section">
        <div class="volume-heading"><span class="control-title"><.glyph name="audio"/> Volume</span><strong>{if is_integer(@requested_volume || @volume), do: "#{@requested_volume || @volume}%", else: "—"}</strong></div>
        <div class="volume-row">
          <button type="button" class="volume-button" aria-label="Decrease volume" phx-click="adjust_volume" phx-value-direction="down" phx-target={@myself} disabled={not is_integer(@requested_volume || @volume) or not ApplianceControls.has_command?(@appliance.appliance_commands, "volume")}><.glyph name="minus"/></button>
          <div class="volume-meter" role="meter" aria-label="Volume" aria-valuemin="0" aria-valuemax="100" aria-valuenow={@requested_volume || @volume} aria-valuetext={if is_integer(@requested_volume || @volume), do: "#{@requested_volume || @volume} percent", else: "Unknown"}><span style={"width: #{@requested_volume || @volume || 0}%"}></span></div>
          <button type="button" class="volume-button" aria-label="Increase volume" phx-click="adjust_volume" phx-value-direction="up" phx-target={@myself} disabled={not is_integer(@requested_volume || @volume) or not ApplianceControls.has_command?(@appliance.appliance_commands, "volume")}><.glyph name="plus"/></button>
        </div>
        <p class="control-caption">{cond do
          @requested_volume != nil -> "Requested · Awaiting device report"
          is_integer(@volume) -> "Last reported volume"
          true -> "Waiting for a volume reading"
        end}</p>
      </div>
    </article>
    """
  end
end
