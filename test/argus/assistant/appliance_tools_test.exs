defmodule Argus.Assistant.ApplianceToolsTest do
  use Argus.DataCase

  alias Argus.Assistant.{ApplianceContext, Tools}
  alias Argus.Assistant.Tools.ControlAppliance
  alias Argus.DeviceCommunication.{CommandPipeline, ZigbeeWorker, BluetoothWorker}
  alias Argus.Homes

  setup context do
    {:ok, home} = Homes.create_home(%{name: "House", address: "Test home"})
    {:ok, bedroom} = Homes.create_space(home, %{name: "Bedroom"})
    {:ok, kitchen} = Homes.create_space(home, %{name: "Kitchen"})
    {:ok, other_home} = Homes.create_home(%{name: "Other house", address: "Other home"})

    bedroom_light = appliance(bedroom, "Light", "bedroom-light")
    kitchen_light = appliance(kitchen, "Light", "kitchen-light")
    whole_home = appliance(home, "Thermostat", "thermostat")
    foreign_light = appliance(other_home, "Light", "foreign-light")

    for light <- [bedroom_light, kitchen_light, foreign_light] do
      command(light, "on", "write", [["static", 1]])
      command(light, "brightness", "write", [["max", 0], ["min", 100]])
      command(light, "brightness", "read", [["div", 1]])
    end

    command(whole_home, "on", "write", [["static", 1]])
    command(bedroom_light, "handshake", "lifecycle", [["static", 1]])

    for device <- [bedroom_light, kitchen_light, whole_home, foreign_light] do
      Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(device.mac_address))
    end

    unless context[:manual_ack] do
      Argus.SimulatedWriteResponder.start([bedroom_light, kitchen_light, whole_home, foreign_light])
    end

    %{
      bedroom: bedroom_light,
      kitchen: kitchen_light,
      whole_home: whole_home,
      foreign: foreign_light
    }
  end

  test "directory contains scoped identities and exact read/write capabilities" do
    expected = [
             %{
               :name => "Light",
               :space => "Bedroom",
               :read => ["brightness"],
               :write => ["brightness", "on"]
             },
             %{
               :name => "Light",
               :space => "Kitchen",
               :read => ["brightness"],
               :write => ["brightness", "on"]
             },
             %{
               :name => "Thermostat",
               :space => nil,
               :read => [],
               :write => ["on"]
             }
           ]

    assert ApplianceContext.directory("house") == Ymlr.document!(expected)

    assert ApplianceContext.directory("missing-home") == "[]"
  end

  test "exact name and space control only the selected appliance" do
    arguments = %{"appliance_name" => "Light", "space" => "Kitchen", "command" => "on", "value" => nil}
    call = %{"function" => %{"name" => "control_appliance", "arguments" => arguments}}

    assert [%{"result" => %{"status" => "acknowledged", "data" => data}}] =
             Task.async(fn -> Tools.execute_tool_calls([call]) end) |> Task.await()

    assert data == %{
             "ok" => true,
             "appliance" => "Light",
             "space" => "Kitchen",
             "command" => "on",
             "value" => nil,
             "status" => "acknowledged"
           }

    assert_receive {:send_command, %{mac_address: "kitchen-light", command: 1}}
    refute_received {:send_command, _}
  end

  test "home-level appliances are accessible" do
    assert %{"ok" => true, "space" => nil} = write("Thermostat", nil, "on", nil)
    assert_receive {:send_command, %{mac_address: "thermostat", command: 1}}
  end

  test "rejects foreign appliances, invalid targets, unknown commands and lifecycle commands" do
    for {name, space, command} <- [
          {"Light", nil, "on"},
          {"Light", "Attic", "on"},
          {"Missing", "Bedroom", "on"},
          {0, "Bedroom", "on"},
          {"Light", 0, "on"},
          {"Light", "Bedroom", "ON"},
          {"Light", "Bedroom", "power"},
          {"Light", "Bedroom", "handshake"}
        ] do
      assert %{"ok" => false} = write(name, space, command, nil)
    end

    assert %{"ok" => false} =
             ControlAppliance.control_appliance(%{
               "appliance_name" => "Light",
               "command" => "on"
             })

    assert %{"ok" => false} =
             ControlAppliance.read_appliance(%{
               "appliance_name" => "Light",
               "space" => "Bedroom",
               "command" => "on"
             })

    refute_received {:send_command, _}
  end

  test "duplicate exact commands fail without dispatching", %{bedroom: light} do
    command(light, "on", "write", [["static", 2]])
    assert %{"ok" => false} = write("Light", "Bedroom", "on", nil)
    refute_received {:send_command, _}
  end

  test "preserves numeric normalization and rejects invalid slider values", %{bedroom: light} do
    for value <- [50, 50.0, "50.0"] do
      assert %{"ok" => true, "value" => 50} = write("Light", "Bedroom", "brightness", value)
      assert_receive {:send_command, %{command: 50}}
    end

    for value <- [nil, -1, 101, "low"] do
      assert %{"ok" => false} = write("Light", "Bedroom", "brightness", value)
    end

    assert %{"ok" => false} = write("Light", "Bedroom", "on", 1)
    refute_received {:send_command, _}

    command(light, "color", "write", [["lookup", [["red", 42]]]])
    assert %{"ok" => true, "value" => "red"} = write("Light", "Bedroom", "color", "red")
    assert_receive {:send_command, %{command: 42}}
  end

  test "reads the exact property and returns its authoritative room", %{bedroom: light} do
    topic = CommandPipeline.synchronous_appliance_topic(light.mac_address)
    Phoenix.PubSub.subscribe(Argus.PubSub, topic)

    task =
      Task.async(fn ->
        ControlAppliance.read_appliance(%{
          "appliance_name" => "Light",
          "space" => "Bedroom",
          "command" => "brightness"
        })
      end)

    assert_receive {:send_command, %{mac_address: "bedroom-light", request_id: request_id}}, 1000

    Phoenix.PubSub.broadcast(Argus.PubSub, topic, {
      :state_update,
      %{
        "request_id" => request_id,
        "endpoint" => 1,
        "cluster" => 8,
        "data" => %{"attribute" => 0, "value" => 40}
      }
    })

    assert %{"ok" => true, "space" => "Bedroom", "value" => 40} = Task.await(task)
  end

  @tag :manual_ack
  test "write acknowledgment is correlated, and an unrelated report is not an acknowledgment",
       %{bedroom: light} do
    topic = CommandPipeline.synchronous_appliance_topic(light.mac_address)
    Phoenix.PubSub.subscribe(Argus.PubSub, topic)

    task = Task.async(fn -> execute("control_appliance", "on", nil) end)
    assert_receive {:send_command, %{request_id: id, mac_address: mac}}, 1000
    ZigbeeWorker.handle_daemon_info(%{"command_result" => %{
      "request_id" => id + 1, "mac_address" => mac, "status" => "acknowledged"
    }}, %{})
    ZigbeeWorker.handle_daemon_info(%{"synchronous_state_update" => %{
      "request_id" => id, "mac_address" => mac,
      "data" => %{"attribute" => 0, "value" => 1}
    }}, %{})
    assert Task.yield(task, 20) == nil

    ZigbeeWorker.handle_daemon_info(%{"command_result" => %{
      "request_id" => id, "mac_address" => mac, "status" => "acknowledged"
    }}, %{})
    assert %{"status" => "acknowledged", "data" => %{"ok" => true}} = Task.await(task)
  end

  @tag :manual_ack
  test "device rejection and missing explicit acknowledgment have distinct outcomes",
       %{bedroom: light} do
    Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.synchronous_appliance_topic(light.mac_address))

    for {outcome, extra, expected} <- [
          {"failed", %{"error" => "ZCL failure"}, "failed"},
          {"dispatched", %{}, "dispatched"}
        ] do
      task = Task.async(fn -> execute("control_appliance", "on", nil) end)
      assert_receive {:send_command, %{request_id: id, mac_address: mac}}, 1000

      ZigbeeWorker.handle_daemon_info(%{"command_result" =>
        Map.merge(%{"request_id" => id, "mac_address" => mac, "status" => outcome}, extra)
      }, %{})

      result = Task.await(task)
      assert result["status"] == expected
      if expected == "failed", do: assert(result["detail"] =~ "ZCL failure")
    end
  end

  @tag :manual_ack
  test "disconnected Zigbee worker and Bluetooth daemon errors reach the requesting tool",
       %{bedroom: light} do
    Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.synchronous_appliance_topic(light.mac_address))

    task = Task.async(fn -> execute("control_appliance", "on", nil) end)
    assert_receive {:send_command, payload}, 1000
    ZigbeeWorker.handle_info({:send_command, payload}, %{connection: "disconnected"})
    assert %{"status" => "failed", "detail" => detail} = Task.await(task)
    assert detail =~ "Zigbee coordinator is not connected"

    task = Task.async(fn -> execute("read_appliance", "brightness", nil) end)
    assert_receive {:send_command, %{request_id: id, mac_address: mac}}, 1000
    BluetoothWorker.handle_daemon_info(%{"command_result" => %{
      "request_id" => id, "mac_address" => mac, "status" => "failed", "error" => "Read rejected"
    }}, %{appliance: light})
    assert %{"status" => "failed", "detail" => detail} = Task.await(task)
    assert detail =~ "Read rejected"
  end

  @tag :manual_ack
  test "Bluetooth write acknowledgment is returned to the assistant" do
    home = Homes.get_home_by_slug("house")
    bedroom = Homes.get_space_by_slug(home, "bedroom")
    {:ok, noise_maker} = Homes.create_appliance(bedroom, %{
      name: "Noise Maker", mac_address: "noise-maker", protocol: "bluetooth"
    })
    {:ok, _} = Homes.create_appliance_command(noise_maker, %{
      name: "on", command_type: "write", uuid: "characteristic", command: [["static", [1]]]
    })
    Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.synchronous_appliance_topic(noise_maker.mac_address))

    task = Task.async(fn ->
      ControlAppliance.control_appliance(%{
        "appliance_name" => "Noise Maker", "space" => "Bedroom", "command" => "on", "value" => nil
      })
    end)
    assert_receive {:send_command, %{request_id: id, command: [1], mac_address: mac}}, 1000

    BluetoothWorker.handle_daemon_info(%{"command_result" => %{
      "request_id" => id, "mac_address" => mac, "status" => "acknowledged"
    }}, %{appliance: noise_maker})

    assert %{"ok" => true, "status" => "acknowledged"} = Task.await(task)
  end

  @tag :manual_ack
  test "missing write response is timed out rather than reported successful", %{bedroom: light} do
    Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.synchronous_appliance_topic(light.mac_address))
    task = Task.async(fn -> execute("control_appliance", "on", nil) end)
    assert_receive {:send_command, %{request_id: _}}, 1000
    assert %{"status" => "timed_out", "data" => %{"ok" => false}, "detail" => detail} =
             Task.await(task, 7000)
    assert detail =~ "may have occurred"
  end

  test "unknown tools and invalid math arguments return structured outcomes" do
    [unknown, math] = Tools.execute_tool_calls([
      %{"function" => %{"name" => "not_a_tool", "arguments" => %{}}},
      %{"function" => %{"name" => "evaluate_math", "arguments" => %{}}}
    ])

    assert unknown["result"]["status"] == "unavailable"
    assert unknown["result"]["data"]["ok"] == false
    assert math["result"]["status"] == "failed"
    assert math["result"]["detail"] =~ "Invalid LaTeX"
  end

  defp execute(name, command, value) do
    arguments = %{
      "appliance_name" => "Light",
      "space" => "Bedroom",
      "command" => command,
      "value" => value
    }

    [call] = Tools.execute_tool_calls([%{"function" => %{"name" => name, "arguments" => arguments}}])
    call["result"]
  end

  defp appliance(parent, name, address) do
    {:ok, appliance} =
      Homes.create_appliance(parent, %{name: name, mac_address: address, protocol: "zigbee"})

    appliance
  end

  defp command(appliance, name, type, pipeline) do
    {:ok, command} =
      Homes.create_appliance_command(appliance, %{
        name: name,
        command_type: type,
        command: pipeline,
        endpoint: 1,
        cluster: 8,
        attribute: 0
      })

    command
  end

  defp write(name, space, command, value) do
    Task.async(fn ->
      ControlAppliance.control_appliance(%{
        "appliance_name" => name,
        "space" => space,
        "command" => command,
        "value" => value
      })
    end)
    |> Task.await()
  end
end
