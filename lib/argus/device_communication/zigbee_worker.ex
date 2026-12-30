defmodule Argus.DeviceCommunication.ZigbeeWorker do
  use GenServer
  require Logger

  alias Argus.DeviceCommunication.CommandPipeline

  def start_link(_) do
    GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  end

  def init(_) do
    port = Port.open({:spawn, "python assets/scripts/zigbee_daemon.py"}, [ #CHANGEME: usually "python3" for mac and "python" for windows
      :binary,
      :exit_status,
      {:line, 4096}
    ])

    Argus.Homes.list_appliances()
    |> Enum.filter(&(&1.protocol == "zigbee"))
    |> Enum.each(fn appliance ->
          Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(appliance.mac_address))
          Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.synchronous_appliance_topic(appliance.mac_address))
    end)

    {:ok, %{port: port, connection: "connecting"}}
  end



  def handle_info({:send_command, command}, %{connection: "connected", port: port} = state) do
    payload = Jason.encode!(command) <> "\n"
    try do
      Port.command(port, payload)
    rescue
      error in [ArgumentError, ErlangError] ->
        CommandPipeline.publish_command_error(command, Exception.message(error))
    end

    {:noreply, state}
  end

  def handle_info({:send_command, command}, %{connection: _connection} = state) do
    CommandPipeline.publish_command_error(command, "Zigbee coordinator is not connected")

    {:noreply, state}
  end

  def handle_info({_, {:data, {:eol, line}}}, state) do
    line
    |> Jason.decode!()
    |> handle_daemon_info(state)
  end

  def handle_info({_, {:exit_status, status}}, state) do
    level = if status == 0, do: :warning, else: :error
    Logger.log(level, "Zigbee daemon: exited (status #{status})")

    Argus.Homes.list_appliances()
    |> Enum.filter(&(&1.protocol == "zigbee"))
    |> Enum.each(fn appliance ->
          Phoenix.PubSub.broadcast_from(
            Argus.PubSub,
            self(),
            CommandPipeline.appliance_topic(appliance.mac_address),
            {:connection, "disconnected"}
          )
    end)

    {:noreply, %{state | connection: "disconnected"}}
  end

  def handle_info(message, state) do
    Logger.warning("Zigbee worker: unexpected message: #{inspect(message)}")
    {:noreply, state}
  end

  def handle_daemon_info(%{"command_result" => result}, state) do
    CommandPipeline.publish_command_result(result)
    {:noreply, state}
  end

  def handle_daemon_info(%{"synchronous_state_update" => %{"mac_address" => mac_address} = state_update}, state) do
    Phoenix.PubSub.broadcast_from(
      Argus.PubSub,
      self(),
      CommandPipeline.synchronous_appliance_topic(mac_address),
      {:state_update, state_update}
    )
    {:noreply, state}
  end

  def handle_daemon_info(%{"state_update" => %{"mac_address" => mac_address} = state_update}, state) do
    Phoenix.PubSub.broadcast_from(
      Argus.PubSub,
      self(),
      CommandPipeline.appliance_topic(mac_address),
      {:state_update, state_update}
    )
    {:noreply, state}
  end

  def handle_daemon_info(%{"connection" => connection}, state) do
    if connection != state.connection do
      Logger.debug("Zigbee daemon: coordinator connection: #{connection}")
    end

    Argus.Homes.list_appliances()
    |> Enum.filter(&(&1.protocol == "zigbee"))
    |> Enum.each(fn appliance ->
          Phoenix.PubSub.broadcast_from(
            Argus.PubSub,
            self(),
            CommandPipeline.appliance_topic(appliance.mac_address),
            {:connection, connection}
          )
    end)

    {:noreply, %{state | connection: connection}}
  end

  def handle_daemon_info(%{"error" => error_msg, "mac_address" => mac_address}, state) do
    Logger.warning("Zigbee daemon: device #{mac_address} reported an error: #{error_msg}")
    Phoenix.PubSub.broadcast_from(
      Argus.PubSub,
      self(),
      CommandPipeline.appliance_topic(mac_address),
      {:error, error_msg}
    )

    {:noreply, state}
  end

  def handle_daemon_info(%{"error" => error_msg}, state) do
    Logger.error("Zigbee daemon: #{error_msg}")

    Argus.Homes.list_appliances()
    |> Enum.filter(&(&1.protocol == "zigbee"))
    |> Enum.each(fn appliance ->
      Phoenix.PubSub.broadcast_from(
        Argus.PubSub,
        self(),
        CommandPipeline.appliance_topic(appliance.mac_address),
        {:error, error_msg}
      )
    end)

    {:noreply, state}
  end

  def handle_daemon_info(message, state) do
    Logger.warning("Zigbee daemon: unexpected message: #{inspect(message)}")
    {:noreply, state}
  end
end
