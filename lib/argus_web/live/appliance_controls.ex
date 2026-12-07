defmodule ArgusWeb.ApplianceControls do
  use Phoenix.Component

  alias Argus.Homes
  alias Argus.DeviceCommunication.CommandPipeline

  def update(%{appliance: appliance} = assigns, socket) do
    read_cmds = Homes.list_commands_of_type_in_appliance(appliance, "read")

    socket =
      socket
      |> assign(assigns)
      |> assign_new(:power, fn -> nil end)
      |> assign_new(:volume, fn -> nil end)
      |> assign_new(:_read_index, fn ->
        # index by name and also keep by-uuid for quick filtering
        %{
          by_name: Map.new(read_cmds, &{&1.name, &1}),
          by_uuid: Enum.group_by(read_cmds, & &1.uuid)
        }
      end)
      |> then(fn socket ->
        Enum.reduce(read_cmds, socket, fn cmd, s2 ->
          assign_new(s2, String.to_atom(cmd.name), fn -> nil end)
        end)
      end)

    {:ok, socket}
  end

  def update(response = %{state_update: %{"uuid" => uuid}}, socket) do
    read_cmds =
      case socket.assigns[:_read_index] do
        %{by_uuid: by_uuid} -> Map.get(by_uuid, uuid, [])
        _ -> Homes.list_reads_for_uuid(socket.assigns.appliance, uuid)
      end

    socket =
      Enum.reduce(read_cmds, socket, fn cmd, s ->
        val = CommandPipeline.interpret_read(response, cmd.command)
        assign(s, String.to_atom(cmd.name), val)
      end)

    {:ok, socket}
  end

  def update(assigns, socket), do: {:ok, assign(socket, assigns)}

  def handle_event("toggle_power", _params, socket) do
    current = socket.assigns.power
    next = if current == "on", do: "off", else: "on"

    CommandPipeline.write_payload(socket.assigns.appliance, next, "write")
    |> CommandPipeline.send_command_to_device()

    {:noreply, assign(socket, :power, next)}
  end

  attr :appliance, :map, required: true
  attr :power, :any, required: true
  attr :myself, :any, required: true

  def power_controls(assigns) do
    ~H"""
    <div class="device-heading">
      <span class="dashboard-mark" aria-hidden="true">⏻</span>
      <div>
        <h3>{@appliance.name}</h3>
        <p>{power_status(@power)}</p>
      </div>
      <button
        :if={
          has_command?(@appliance.appliance_commands, "on") and
            has_command?(@appliance.appliance_commands, "off")
        }
        type="button"
        role="switch"
        aria-label={"Power for #{@appliance.name}"}
        aria-checked={to_string(@power == "on")}
        class="device-switch"
        phx-click="toggle_power"
        phx-target={@myself}
      >
      </button>
    </div>
    """
  end

  defp power_status("on"), do: "On"
  defp power_status("off"), do: "Off"
  defp power_status(_), do: "Power unknown"

  defp has_command?(commands, name) do
    Enum.any?(commands, &(&1.name == name))
  end
end
