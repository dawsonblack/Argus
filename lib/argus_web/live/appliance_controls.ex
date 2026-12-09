defmodule ArgusWeb.ApplianceControls do
  use Phoenix.Component
  import ArgusWeb.StewardComponents
  alias Argus.Homes
  alias Argus.DeviceCommunication.CommandPipeline

  def update(%{appliance: appliance} = assigns, socket) do
    read_cmds = Homes.list_commands_of_type_in_appliance(appliance, "read")
    socket =
      socket
      |> assign(assigns)
      |> assign_new(:reported, fn -> %{} end)
      |> assign_new(:requested, fn -> %{} end)
      |> assign(:_read_index, Enum.group_by(read_cmds, & &1.uuid))
    {:ok, socket}
  end

  def update(response = %{state_update: %{"uuid" => uuid}}, socket) when is_binary(uuid) do
    read_cmds = Map.get(socket.assigns._read_index, uuid, [])
    socket =
      Enum.reduce(read_cmds, socket, fn cmd, s ->
        value = CommandPipeline.interpret_read(response, cmd.command)

        update_reported_property(s, cmd.name, value)
      end)

    {:ok, socket}
  end

  def update(%{state_update: %{"cluster" => 6, "endpoint" => endpoint,
      "data" => %{"attribute" => 0, "value" => value}}}, socket) when value in [0, 1, false, true] do
    configured? = Enum.any?(socket.assigns[:_read_commands] || [], fn command ->
      command.name == "power" and command.cluster == 6 and command.endpoint == endpoint
    end)
    if socket.assigns.appliance.protocol == "zigbee" and configured? do
      {:ok, assign(socket, power: if(value in [1, true], do: "on", else: "off"), requested_power: nil)}
    else
      {:ok, socket}
    end
  end

  def update(%{state_update: _}, socket), do: {:ok, socket}
  def update(assigns, socket), do: {:ok, assign(socket, assigns)}

  def handle_event("toggle_power", _params, socket) do
    current = effective_value(socket, "power")
    next = if current == "on", do: "off", else: "on"

    handle_event("set_power", %{"value" => next}, socket)
  end

  def handle_event("set_power", %{"power" => next}, socket) when next in ["on", "off"] do
    if has_command?(socket.assigns.appliance.appliance_commands, next) do
      CommandPipeline.write_payload(socket.assigns.appliance, next, "write")
      |> CommandPipeline.send_command_to_device()
      {:noreply, request_property(socket, "power", next)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("set_power", _params, socket), do: {:noreply, socket}

  attr :appliance, :map, required: true
  attr :power, :any, required: true
  attr :requested_power, :any, default: nil
  attr :myself, :any, required: true

  def power_controls(assigns) do
    ~H"""
    <div class="appliance-top">
      <div class={["device-icon", @power == "on" && "device-active"]}><.glyph name={appliance_icon(@appliance)}/></div>
      <div class="device-heading"><h3>{@appliance.name}</h3><p>{protocol_label(@appliance.protocol)}</p></div>
      <span class={["device-state", @power == "on" && "state-on", @requested_power != nil && "state-pending"]}>
        <span class="state-dot"></span>{power_label(@power, @requested_power)}
      </span>
    </div>
    <div class="device-controls" :if={has_command?(@appliance.appliance_commands, "on") and has_command?(@appliance.appliance_commands, "off")}>
      <div><span class="control-title">Power</span><p class="control-caption">{if @power, do: "Last reported: #{reported_label(@power)}", else: "No device report yet"}</p></div>
      <div class="power-options" role="group" aria-label={"Power for #{@appliance.name}"}>
        <button type="button" phx-click="set_power" phx-value-power="off" phx-target={@myself} class={power_option(@power, @requested_power, "off")} aria-pressed={to_string((@requested_power || @power) == "off")}>Off</button>
        <button type="button" phx-click="set_power" phx-value-power="on" phx-target={@myself} class={power_option(@power, @requested_power, "on")} aria-pressed={to_string((@requested_power || @power) == "on")}>On</button>
      </div>
    </div>
    <p class="control-caption" :if={not (has_command?(@appliance.appliance_commands, "on") and has_command?(@appliance.appliance_commands, "off"))}>No on/off commands configured.</p>
    """
  end

  def request_property(socket, property, value) do
    assign(
      socket,
      :requested,
      Map.put(socket.assigns.requested, property, value)
    )
  end

  def effective_value(socket, property) do
    Map.get(
      socket.assigns.requested,
      property,
      Map.get(socket.assigns.reported, property)
    )
  end

  defp update_reported_property(socket, property, value) do
    reported =
      Map.put(socket.assigns.reported, property, value)

    requested =
      case Map.fetch(socket.assigns.requested, property) do
        {:ok, ^value} ->
          Map.delete(socket.assigns.requested, property)

        _ ->
          socket.assigns.requested
      end

    assign(socket, reported: reported, requested: requested)
  end

  def has_command?(commands, name), do: Enum.any?(commands, &(&1.name == name and &1.command_type == "write"))
  defp protocol_label("bluetooth"), do: "Bluetooth"
  defp protocol_label("zigbee"), do: "Zigbee"
  defp protocol_label(other), do: other || "Protocol unknown"
  defp reported_label("on"), do: "On"
  defp reported_label("off"), do: "Off"
  defp reported_label(_), do: "Unknown"
  defp power_label(power, nil), do: reported_label(power)
  defp power_label(_power, requested), do: "#{reported_label(requested)} requested"
  defp power_option(power, requested, option), do: ["power-option", (requested || power) == option && "chosen", requested == option && "unconfirmed"]
end
