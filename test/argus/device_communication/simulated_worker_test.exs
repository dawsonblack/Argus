defmodule Argus.DeviceCommunication.SimulatedWorkerTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureLog

  alias Argus.DeviceCommunication.{CommandPipeline, SimulatedWorker}
  alias Argus.Homes.ApplianceCommand

  test "Zigbee switch and slider reports track writes by appliance and endpoint" do
    mac = "simulated-zigbee"
    other = "simulated-zigbee-other"

    start_supervised!({SimulatedWorker,
      [
        %{mac_address: mac, protocol: "zigbee"},
        %{mac_address: other, protocol: "zigbee"}
      ]})

    :ok = Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(mac))

    :ok =
      CommandPipeline.send_command_to_device(%{
        mac_address: mac, endpoint: 1, cluster: 6, command_type: "read", command: 0
      })

    assert_receive {:state_update, %{"cluster" => 6, "data" => %{"value" => 0}}}, 1000
    assert {:state_update, %{"data" => %{"value" => 127}}} = read_zigbee(mac, 1, 8)
    assert {:state_update, %{"data" => %{"value" => 4500}}} = read_zigbee(mac, 1, 0x0405)

    :ok =
      CommandPipeline.send_command_to_device(%{
        mac_address: mac, endpoint: 1, cluster: 6, command: 1
      })
    assert_receive {:state_update, %{"cluster" => 6, "data" => %{"value" => 1}}}, 1000
    assert {:state_update, %{"data" => %{"value" => 1}}} = read_zigbee(mac, 1, 6)
    assert {:state_update, %{"data" => %{"value" => 0}}} = read_zigbee(mac, 2, 6)
    assert {:state_update, %{"data" => %{"value" => 0}}} = read_zigbee(other, 1, 6)

    assert {:command_result, %{"status" => "acknowledged"}} =
             CommandPipeline.send_command_to_device_synchronously(%{
               mac_address: mac, endpoint: 1, cluster: 8, command: [4, [0, 0]]
             })

    assert_receive {:state_update, %{"cluster" => 6, "data" => %{"value" => 0}}}, 1000
    assert_receive {:state_update, %{"cluster" => 8, "data" => %{"value" => 0}}}, 1000
    assert {:state_update, %{"data" => %{"value" => 0}}} = read_zigbee(mac, 1, 8)

    assert {:command_result, %{"status" => "acknowledged"}} =
             CommandPipeline.send_command_to_device_synchronously(%{
               mac_address: mac, endpoint: 1, cluster: 8, command: [0, [127, 0]]
             })

    assert_receive {:state_update, %{"cluster" => 8, "data" => %{"value" => 127}}}, 1000
    refute_received {:state_update, %{"cluster" => 6}}
    assert {:state_update, %{"data" => %{"value" => 0}}} = read_zigbee(mac, 1, 6)
  end

  test "Bluetooth reports preserve both power and volume in the read characteristic" do
    mac = "simulated-bluetooth"
    read = %ApplianceCommand{command_type: "read", uuid: "read-uuid"}

    start_supervised!({SimulatedWorker,
      [%{mac_address: mac, protocol: "bluetooth", appliance_commands: [read, read]}]})

    :ok = Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(mac))
    read_payload = %{mac_address: mac, uuid: read.uuid, command: "read"}

    :ok = CommandPipeline.send_command_to_device(read_payload)
    assert_receive {:state_update, %{"uuid" => "read-uuid", "data" => "3200"}}, 1000

    :ok =
      CommandPipeline.send_command_to_device(%{
        mac_address: mac, uuid: "write-uuid", command: [2, 1]
      })
    assert_receive {:state_update, %{"uuid" => "read-uuid", "data" => "3201"}}, 1000

    :ok =
      CommandPipeline.send_command_to_device(%{
        mac_address: mac, uuid: "write-uuid", command: [1, 75]
      })
    assert_receive {:state_update, %{"uuid" => "read-uuid", "data" => "4b01"}}, 1000

    assert {:state_update, %{"data" => "4b01"}} =
             CommandPipeline.send_command_to_device_synchronously(read_payload)
  end

  test "unsupported commands return a failure instead of producing fake state" do
    mac = "simulated-unsupported"
    start_supervised!({SimulatedWorker, [%{mac_address: mac, protocol: "zigbee"}]})

    capture_log(fn ->
      assert {:command_result, %{"status" => "failed", "error" => "Unsupported simulated device command"}} =
               read_zigbee(mac, 1, 1026)
    end)
  end

  defp read_zigbee(mac, endpoint, cluster) do
    CommandPipeline.send_command_to_device_synchronously(%{
      mac_address: mac,
      endpoint: endpoint,
      cluster: cluster,
      command_type: "read",
      command: 0
    })
  end
end
