defmodule Argus.DeviceCommunication.BluetoothWorker do
  use GenServer
  require Logger

  alias Argus.DeviceCommunication.CommandPipeline
  alias Argus.Homes

  def start_link(appliance) do
    GenServer.start_link(__MODULE__, appliance, name: via(appliance.id))
  end

  defp via(id),
    do: {:via, Registry, {Argus.DeviceRegistry, id}}

  def init(appliance) do
    port = Port.open({:spawn, "python assets/scripts/bluetooth_daemon.py"}, [ #CHANGEME: usually "python3" for mac and "python" for windows
      :binary,
      :exit_status,
      {:line, 4096}
    ])

    init_payload =
      appliance
      |> CommandPipeline.handshake_payload("handshake", "lifecycle")
      |> Map.put("read", Homes.list_commands_of_type_in_appliance(appliance, "read")
                          |> Enum.map(& &1.uuid)
                          |> Enum.uniq()
                )
      |> Jason.encode!()
      |> then(&(&1 <> "\n"))

    Port.command(port, init_payload)

    Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(appliance.mac_address))
    Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.synchronous_appliance_topic(appliance.mac_address))

    {:ok, %{appliance: appliance, port: port, connection: "connected"}}
  end

  def handle_info({:send_command, command}, %{connection: "disconnected"} = state) do
    CommandPipeline.publish_command_error(command, "Device is not connected")
    {:noreply, state}
  end

  def handle_info({:send_command, command}, %{port: port} = state) do
    payload = Jason.encode!(command) <> "\n"
    try do
      Port.command(port, payload)
    rescue
      error in [ArgumentError, ErlangError] ->
        CommandPipeline.publish_command_error(command, Exception.message(error))
    end

    {:noreply, state}
  end

  def handle_info({_, {:data, {:eol, line}}}, state) do
    line
    |> Jason.decode!()
    |> handle_daemon_info(state)
  end

  def handle_info({_, {:exit_status, status}}, %{appliance: appliance} = state) do
    level = if status == 0, do: :warning, else: :error
    Logger.log(level, "Bluetooth daemon: exited for device #{appliance.mac_address} (status #{status})")
    Phoenix.PubSub.broadcast_from(
      Argus.PubSub,
      self(),
      CommandPipeline.appliance_topic(appliance.mac_address),
      {:connection, "disconnected"}
    )
    {:noreply, %{state | connection: "disconnected"}}
  end

  def handle_info(message, state) do
    Logger.warning("Bluetooth worker: unexpected message: #{inspect(message)}")
    {:noreply, state}
  end

  def handle_daemon_info(%{"command_result" => result}, state) do
    CommandPipeline.publish_command_result(result)
    {:noreply, state}
  end

  def handle_daemon_info(%{"synchronous_state_update" => %{} = state_update}, %{appliance: appliance} = state) do
    Phoenix.PubSub.broadcast_from(
      Argus.PubSub,
      self(),
      CommandPipeline.synchronous_appliance_topic(appliance.mac_address),
      {:state_update, state_update}
    )
    {:noreply, state}
  end

  def handle_daemon_info(%{"state_update" => %{} = state_update}, %{appliance: appliance} = state) do
    Phoenix.PubSub.broadcast_from(
      Argus.PubSub,
      self(),
      CommandPipeline.appliance_topic(appliance.mac_address),
      {:state_update, state_update}
    )
    {:noreply, state}
  end

  def handle_daemon_info(%{"connection" => connection}, %{appliance: appliance} = state) do
    if connection != state.connection do
      Logger.debug("Bluetooth daemon: device #{appliance.mac_address} connection: #{connection}")
    end

    Phoenix.PubSub.broadcast_from(
      Argus.PubSub,
      self(),
      CommandPipeline.appliance_topic(appliance.mac_address),
      {:connection, connection}
    )
    {:noreply, %{state | connection: connection}}
  end

  def handle_daemon_info(%{"error" => error_msg}, %{appliance: appliance} = state) do
    Logger.warning("Bluetooth daemon: device #{appliance.mac_address} reported an error: #{error_msg}")
    Phoenix.PubSub.broadcast_from(
      Argus.PubSub,
      self(),
      CommandPipeline.appliance_topic(appliance.mac_address),
      {:error, error_msg}
    )
    {:noreply, state}
  end

  def handle_daemon_info(message, state) do
    Logger.warning("Bluetooth daemon: unexpected message: #{inspect(message)}")
    {:noreply, state}
  end
end
