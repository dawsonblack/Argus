defmodule ArgusWeb.StewardComponentsApplianceIconTest do
  use ExUnit.Case, async: true

  alias ArgusWeb.StewardComponents

  test "appliance icons are chosen by name" do
    for {name, expected} <- [
          {"Kitchen Light", "light"},
          {"Bedside Lamp", "light"},
          {"Chandelier", "light"},
          {"Wall Sconce", "light"},
          {"Lantern", "light"},
          {"Noise Maker", "audio"},
          {"Speakers", "audio"},
          {"Horn", "audio"},
          {"Stereo", "audio"},
          {"Audio System", "audio"},
          {"Soundbar", "audio"},
          {"Subwoofer", "audio"},
          {"Ceiling Fan", "fan"},
          {"Range Hood", "fan"},
          {"Blower", "fan"},
          {"Ventilator", "fan"},
          {"BedJet", "fan"},
          {"Front Door Lock", "lock"},
          {"Deadbolt", "lock"},
          {"SmartLock", "lock"},
          {"Door-Lock", "lock"},
          {"Garage Door", "door"},
          {"Front Door", "door"},
          {"Side Gate", "door"},
          {"Garage Opener", "door"}
        ] do
      assert StewardComponents.appliance_icon(%{name: name}) == expected, name
    end
  end

  test "unmatched names fall back to cell composition" do
    power = %{type: "switch", appliance_commands: [%{role: "activation_state", name: "Power"}]}
    switch = %{type: "switch", appliance_commands: [%{role: "activation_state", name: "position"}]}
    slider = %{type: "slider", appliance_commands: [%{role: "value", name: "power"}]}

    for {cells, expected} <- [
          {[power], "power"},
          {[switch, slider, power], "power"},
          {[switch], "switch"},
          {[slider], "slider"},
          {[switch, slider], "appliance"},
          {[switch, switch], "appliance"},
          {[slider, slider], "appliance"},
          {[], "appliance"}
        ] do
      assert StewardComponents.appliance_icon(%{name: "Device", appliance_cells: cells}) == expected
    end

    assert StewardComponents.appliance_icon(%{name: "Lamp", appliance_cells: [switch]}) == "light"
    assert StewardComponents.appliance_icon(%{name: "Speakers", appliance_cells: [power]}) == "audio"

    direct_read = %{appliance_cell_id: nil, command_type: "read"}
    lifecycle = %{appliance_cell_id: nil, command_type: "lifecycle"}

    assert StewardComponents.appliance_icon(%{
             name: "Device", appliance_cells: [slider], appliance_commands: [direct_read]
           }) == "appliance"

    assert StewardComponents.appliance_icon(%{
             name: "Device", appliance_cells: [switch], appliance_commands: [lifecycle]
           }) == "switch"
  end

  test "specific names do not match unrelated substrings" do
    for name <- ["Clock", "Outdoor Sensor", "Fantastic Outlet", "Block Heater"] do
      assert StewardComponents.appliance_icon(%{name: name}) == "appliance", name
    end
  end

  test "names are case insensitive and support separators" do
    assert StewardComponents.appliance_icon(%{name: "CEILING_FAN"}) == "fan"
    assert StewardComponents.appliance_icon(%{name: "WHITE-NOISE-MAKER"}) == "audio"
    assert StewardComponents.appliance_icon(%{name: "DEAD-BOLT"}) == "lock"
  end

  test "ambiguous names and missing names retain deterministic behavior" do
    assert StewardComponents.appliance_icon(%{name: "Outdoor Door Light"}) == "light"
    assert StewardComponents.appliance_icon(%{name: "Ceiling Fan Light"}) == "light"
    assert StewardComponents.appliance_icon(%{name: "Garage Door Lock"}) == "lock"
    assert StewardComponents.appliance_icon(%{name: nil}) == "appliance"
    assert StewardComponents.appliance_icon(%{name: ""}) == "appliance"
  end
end
