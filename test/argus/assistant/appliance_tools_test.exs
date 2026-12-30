defmodule Argus.Assistant.ApplianceToolsTest do
  use Argus.DataCase

  alias Argus.Assistant.{ApplianceContext, Tools}
  alias Argus.Assistant.Tools.ControlAppliance
  alias Argus.DeviceCommunication.CommandPipeline
  alias Argus.Homes

  setup do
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

    assert [%{"result" => %{"status" => "dispatched", "data" => data}}] =
             Task.async(fn -> Tools.execute_tool_calls([call]) end) |> Task.await()

    assert data == %{
             "ok" => true,
             "appliance" => "Light",
             "space" => "Kitchen",
             "command" => "on",
             "value" => nil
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
