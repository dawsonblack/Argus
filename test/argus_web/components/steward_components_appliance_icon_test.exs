defmodule ArgusWeb.StewardComponentsApplianceIconTest do
  use ExUnit.Case, async: true

  alias ArgusWeb.StewardComponents

  test "appliance icons are chosen by name, independent of control type" do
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
          {"Garage Opener", "door"},
          {"Espresso Machine", "power"},
          {"Blackout Blinds", "power"},
          {"Temperature Sensor", "power"}
        ],
        type <- [:switch, :switch_slider] do
      assert StewardComponents.appliance_icon(%{name: name, type: type}) == expected,
             inspect({name, type})
      assert StewardComponents.appliance_icon(%{name: name}) == expected
    end
  end

  test "specific names do not match unrelated substrings" do
    for name <- ["Clock", "Outdoor Sensor", "Fantastic Outlet", "Block Heater"] do
      assert StewardComponents.appliance_icon(%{name: name}) == "power", name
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
    assert StewardComponents.appliance_icon(%{name: nil}) == "power"
    assert StewardComponents.appliance_icon(%{name: ""}) == "power"
  end
end
