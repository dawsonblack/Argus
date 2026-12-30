defmodule Argus.DeviceCommunication.CommandPipelineTest do
  use ExUnit.Case, async: true
  import ExUnit.CaptureLog

  alias Argus.DeviceCommunication.CommandPipeline
  alias Argus.Homes.ApplianceCommand

  test "interprets multiple Bluetooth properties from one characteristic" do
    commands = [
      %ApplianceCommand{
        name: "power",
        command_type: "read",
        uuid: "characteristic",
        command: Jason.encode!([["charat", 3], ["int", 10], ["eq", 1], ["ifelse", "on", "off"]])
      },
      %ApplianceCommand{
        name: "volume",
        command_type: "read",
        uuid: "CHARACTERISTIC",
        command: Jason.encode!([["substr", 0, 2], ["int", 16]])
      }
    ]

    state = %{"uuid" => "Characteristic", "data" => "3201"}

    assert CommandPipeline.read_updates(%{protocol: "bluetooth"}, commands, state) ==
             %{"power" => "on", "volume" => 50}
  end

  test "matches Zigbee reads by endpoint, cluster and attribute" do
    command = %ApplianceCommand{
      name: "power",
      command_type: "read",
      endpoint: 1,
      cluster: 6,
      attribute: 0,
      command: Jason.encode!([["lookup", [[0, "off"], [1, "on"], [false, "off"], [true, "on"]]]])
    }

    commands = [
      command,
      %{command | name: "other_endpoint", endpoint: 2},
      %{command | name: "other_cluster", cluster: 8},
      %{command | name: "other_attribute", attribute: 1},
      %{command | name: "missing_attribute", attribute: nil},
      %{command | name: "write_only", command_type: "write"}
    ]

    for {raw_value, expected} <- [{0, "off"}, {1, "on"}, {false, "off"}, {true, "on"}] do
      state = %{
        "endpoint" => 1,
        "cluster" => 6,
        "data" => %{"attribute" => 0, "value" => raw_value}
      }

      assert CommandPipeline.read_updates(%{protocol: "zigbee"}, commands, state) ==
               %{"power" => expected}
    end

    invalid = %{"endpoint" => 1, "cluster" => 6, "data" => %{"attribute" => 0, "value" => 255}}
    assert CommandPipeline.read_updates(%{protocol: "zigbee"}, commands, invalid) == %{}
    assert CommandPipeline.read_updates(%{protocol: "zigbee"}, commands, %{}) == %{}
  end

  test "interprets arbitrary Zigbee properties and isolates malformed pipelines" do
    command = %ApplianceCommand{
      name: "temperature",
      command_type: "read",
      endpoint: 1,
      cluster: 0x0402,
      attribute: 0,
      command: Jason.encode!([["div", 100]])
    }

    malformed = %{command | name: "invalid", command: "not JSON"}
    boolean = %{command | name: "below_threshold", command: Jason.encode!([["lt", 0]])}
    state = %{"endpoint" => 1, "cluster" => 0x0402, "data" => %{"attribute" => 0, "value" => 2200}}

    assert CommandPipeline.read_updates(%{protocol: "zigbee"}, [malformed, command, boolean], state) ==
             %{"temperature" => 22, "below_threshold" => false}
  end

  test "appliance topics are case insensitive without changing device addresses" do
    assert CommandPipeline.appliance_topic("AA:BB:CC") == "appliance:aa:bb:cc"
    assert CommandPipeline.synchronous_appliance_topic("AA:BB:CC") == "appliance-sync:aa:bb:cc"
  end

  test "failed and timed out command results are logged with their request identifiers" do
    for status <- ["failed", "timed_out"] do
      log =
        capture_log(fn ->
          assert :ok =
                   CommandPipeline.publish_command_result(%{
                     "mac_address" => "logging-test-device",
                     "request_id" => 42,
                     "status" => status,
                     "error" => "No response"
                   })
        end)

      assert log =~ "device logging-test-device request 42 #{status}"
      assert log =~ "No response"
    end
  end

  test "correlated and uncorrelated command rejections are each logged once" do
    for command <- [
          %{mac_address: "logging-test-rejection", request_id: 43},
          %{mac_address: "logging-test-rejection"}
        ] do
      log =
        capture_log(fn ->
          assert :ok = CommandPipeline.publish_command_error(command, "Device unavailable")
        end)

      assert length(:binary.matches(log, "device logging-test-rejection")) == 1
      assert log =~ "Device unavailable"
    end
  end

  test "missing synchronous responses are logged without changing the timeout result" do
    log =
      capture_log(fn ->
        assert :timeout =
                 CommandPipeline.send_command_to_device_synchronously(
                   %{mac_address: "logging-test-timeout", command: "read"},
                   0
                 )
      end)

    assert log =~ "device logging-test-timeout request"
    assert log =~ "timed out after 0 ms"
  end
end
