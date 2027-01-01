defmodule ArgusWeb.ApplianceLive do
  use Phoenix.LiveComponent
  import ArgusWeb.StewardComponents
  alias Argus.DeviceCommunication.CommandPipeline
  alias ArgusWeb.ApplianceControls, as: Controls

  def update(%{state_update: state}, socket) do
    appliance = socket.assigns.appliance

    # Mark each new report, including ones that repeat a previous value.
    reports =
      CommandPipeline.read_updates(appliance, appliance.appliance_commands, state, :id)
      |> Map.new(fn {id, value} -> {id, {make_ref(), value}} end)

    {:ok, assign(socket, :reports, Map.merge(socket.assigns.reports, reports))}
  end

  def update(assigns, socket) do
    {:ok,
     socket
     |> assign(assigns)
     |> assign_new(:reports, fn -> %{} end)
     |> assign_new(:notice, fn -> nil end)}
  end

  def handle_event("read_direct", %{"command" => id}, socket) do
    if command = find_direct_command(socket, id, "read") do
      CommandPipeline.read_command_payload(socket.assigns.appliance, command)
      |> CommandPipeline.send_command_to_device()
    end

    {:noreply, socket}
  end

  def handle_event("write_direct", %{"command" => id} = params, socket) do
    case find_direct_command(socket, id, "write") do
      nil ->
        {:noreply, socket}

      command ->
        if CommandPipeline.requires_value?(command) do
          case String.trim(params["value"] || "") do
            "" -> {:noreply, assign(socket, :notice, "A value is required.")}
            value -> dispatch_direct(socket, command, parse_value(value))
          end
        else
          dispatch_direct(socket, command, nil)
        end
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp dispatch_direct(socket, command, input) do
    notice =
      case Controls.dispatch(socket.assigns.appliance, command, input) do
        :ok -> "#{Controls.label(command)} dispatched · State not verified"
        {:error, _} -> Controls.error_message(command)
      end

    {:noreply, assign(socket, :notice, notice)}
  end

  defp parse_value(value) do
    case Jason.decode(value) do
      {:ok, parsed} -> parsed
      _ -> value
    end
  end

  defp find_direct_command(socket, id, type) do
    Enum.find(socket.assigns.appliance.appliance_commands, fn command ->
      is_nil(command.appliance_cell_id) and
        command.command_type == type and to_string(command.id) == id
    end)
  end

  defp cell_component(%{type: "switch"}), do: ArgusWeb.SwitchCellLive
  defp cell_component(%{type: "slider"}), do: ArgusWeb.SliderCellLive

  def render(assigns) do
    appliance = assigns.appliance
    cells = Enum.sort_by(appliance.appliance_cells, & &1.id)

    direct =
      appliance.appliance_commands
      |> Enum.filter(&(is_nil(&1.appliance_cell_id) and &1.command_type in ["read", "write"]))
      |> Enum.sort_by(& &1.id)

    assigns = assign(assigns, cells: cells, direct: direct, icon: appliance_icon(appliance))

    ~H"""
    <article id={"appliance-#{@appliance.slug}"} class="appliance-card">
      <div class="appliance-top">
        <div class="device-icon" data-icon={@icon}>
          <.glyph name={if @icon == "audio", do: "audio-idle", else: @icon} class="device-icon-idle"/>
          <.glyph name={"#{@icon}-active"} class="device-icon-active"/>
        </div>
        <div class="device-heading">
          <h3>{@appliance.name}</h3><p>{Controls.protocol_label(@appliance.protocol)}</p>
        </div>
      </div>

      <.live_component
        :for={cell <- @cells}
        module={cell_component(cell)}
        id={"cell-#{cell.id}"}
        cell={cell}
        appliance={@appliance}
        reports={Map.take(@reports, Enum.map(cell.appliance_commands, & &1.id))}
      />

      <div :for={command <- @direct} id={"direct-command-#{command.id}"} class="device-controls">
        <div :if={command.command_type == "read"}>
          <span class="control-title">{Controls.label(command)}</span>
          <strong>{Controls.display_value(Controls.report_value(Map.get(@reports, command.id)))}</strong>
        </div>
        <button :if={command.command_type == "read"} class="button secondary" type="button"
            phx-click="read_direct" phx-value-command={command.id} phx-target={@myself}>Refresh</button>

        <form :if={command.command_type == "write"} phx-submit="write_direct" phx-target={@myself} class="direct-command-form">
          <input type="hidden" name="command" value={command.id}/>
          <input :if={CommandPipeline.requires_value?(command)} type="text" name="value"
              aria-label={Controls.label(command)} placeholder="Value" required/>
          <button class="button secondary" type="submit">{Controls.label(command)}</button>
        </form>
      </div>

      <p :if={@cells == [] and @direct == []} class="control-caption">No controls configured.</p>
      <p :if={@notice} class="control-caption" role="status">{@notice}</p>
    </article>
    """
  end
end
