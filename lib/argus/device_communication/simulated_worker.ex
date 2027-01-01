defmodule Argus.DeviceCommunication.SimulatedWorker do
  @moduledoc """
  Development-only simulation of the commands used by the demo appliances.
  State is held in memory; no hardware is accessed.
  """
  use GenServer
  require Logger

  alias Argus.{Homes, Repo}
  alias Argus.DeviceCommunication.CommandPipeline

  def start_link(appliances), do: GenServer.start_link(__MODULE__, appliances)

  @impl true
  def init(:all), do: init(Homes.list_appliances() |> Repo.preload(:appliance_commands))

  def init(appliances) do
    devices =
      Map.new(appliances, fn appliance ->
        mac = appliance.mac_address
        :ok = Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(mac))
        :ok =
          Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.synchronous_appliance_topic(mac))
        {String.downcase(mac), {appliance, %{}}}
      end)

    Logger.info(
      "Device simulation enabled for #{map_size(devices)} appliances; hardware workers are disabled"
    )
    {:ok, devices}
  end

  @impl true
  def handle_info({:send_command, %{mac_address: mac} = payload}, devices) do
    key = String.downcase(mac)
    {appliance, values} = Map.fetch!(devices, key)

    case simulate(appliance, values, payload) do
      {:read, report} ->
        publish_report(payload, report, payload[:synchronous] == true)
        {:noreply, devices}

      {:write, values, reports} ->
        CommandPipeline.publish_command_result(%{
          "mac_address" => mac,
          "request_id" => payload[:request_id],
          "status" => "acknowledged"
        })

        Enum.each(reports, &publish_report(payload, &1, false))
        {:noreply, Map.put(devices, key, {appliance, values})}

      :unsupported ->
        CommandPipeline.publish_command_error(payload, "Unsupported simulated device command")
        {:noreply, devices}
    end
  end

  def handle_info(_message, devices), do: {:noreply, devices}

  defp simulate(
         %{protocol: "zigbee"},
         values,
         %{command_type: "read", endpoint: endpoint, cluster: cluster, command: 0}
       )
       when cluster in [6, 8, 0x0405] do
    {:read, zigbee_report(endpoint, cluster, zigbee_value(values, endpoint, cluster))}
  end

  defp simulate(_appliance, _values, %{command_type: "read"}), do: :unsupported

  defp simulate(
         %{protocol: "zigbee"},
         values,
         %{endpoint: endpoint, cluster: 6, command: command}
       )
       when command in [0, 1, 2] do
    value = if command == 2, do: 1 - zigbee_value(values, endpoint, 6), else: command
    {:write, Map.put(values, {endpoint, 6}, value), [zigbee_report(endpoint, 6, value)]}
  end

  defp simulate(
         %{protocol: "zigbee"},
         values,
         %{endpoint: endpoint, cluster: 8, command: [action, [level, _transition]]}
       )
       when action in [0, 4] and is_integer(level) and level in 0..254 do
    values = Map.put(values, {endpoint, 8}, level)
    reports = [zigbee_report(endpoint, 8, level)]

    # Move to level with on/off also updates the switch on this endpoint.
    if action == 4 do
      power = if level > 0, do: 1, else: 0
      {:write, Map.put(values, {endpoint, 6}, power), [zigbee_report(endpoint, 6, power) | reports]}
    else
      {:write, values, reports}
    end
  end

  defp simulate(%{protocol: "bluetooth"}, values, %{command: "read", uuid: uuid})
       when is_binary(uuid),
       do: {:read, bluetooth_report(uuid, values)}

  defp simulate(%{protocol: "bluetooth"} = appliance, values, %{command: [2, power]})
       when power in [0, 1],
       do: bluetooth_write(appliance, Map.put(values, :power, power))

  defp simulate(%{protocol: "bluetooth"} = appliance, values, %{command: [1, volume]})
       when is_integer(volume) and volume in 0..100,
       do: bluetooth_write(appliance, Map.put(values, :volume, volume))

  defp simulate(_appliance, _values, _payload), do: :unsupported

  defp zigbee_value(values, endpoint, 6), do: Map.get(values, {endpoint, 6}, 0)
  defp zigbee_value(values, endpoint, 8), do: Map.get(values, {endpoint, 8}, 127)
  defp zigbee_value(_values, _endpoint, 0x0405), do: 4500

  defp zigbee_report(endpoint, cluster, value) do
    %{"endpoint" => endpoint, "cluster" => cluster, "data" => %{"attribute" => 0, "value" => value}}
  end

  defp bluetooth_write(appliance, values) do
    reports =
      appliance.appliance_commands
      |> Enum.filter(&(&1.command_type == "read" and is_binary(&1.uuid)))
      |> Enum.map(& &1.uuid)
      |> Enum.uniq()
      |> Enum.map(&bluetooth_report(&1, values))

    {:write, values, reports}
  end

  defp bluetooth_report(uuid, values) do
    volume = Map.get(values, :volume, 50)
    power = Map.get(values, :power, 0)
    %{"uuid" => uuid, "data" => Base.encode16(<<volume, power>>, case: :lower)}
  end

  defp publish_report(payload, report, synchronous?) do
    mac = payload.mac_address
    report = Map.put(report, "mac_address", mac)

    {topic, report} =
      if synchronous? do
        {CommandPipeline.synchronous_appliance_topic(mac),
         Map.put(report, "request_id", payload.request_id)}
      else
        {CommandPipeline.appliance_topic(mac), report}
      end

    Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), topic, {:state_update, report})
  end
end
