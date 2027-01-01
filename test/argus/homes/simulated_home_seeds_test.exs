defmodule Argus.Homes.SimulatedHomeSeedsTest do
  use Argus.DataCase, async: true

  alias Argus.{Homes, LimitCaseSimulatedHomeSeeds}

  test "seeds 100 appliances with cells and standalone commands" do
    appliances =
      LimitCaseSimulatedHomeSeeds.seed!()
      |> Homes.list_appliances_in_home()
      |> Repo.preload([:appliance_cells, :appliance_commands])

    assert length(appliances) == 100

    for {name, types, direct_names} <- [
          {"Espresso Machine", ["switch"], []},
          {"Noise Maker", ["slider", "switch"], ["handshake"]},
          {"BedJet", ["slider", "slider", "switch"], ["handshake", "mode", "mode"]},
          {"Front Door", ["switch"], ["door_state"]},
          {"Dawson's Door", ["switch"], []},
          {"Screen", ["slider"], ["stop"]},
          {"Thermostat", ["slider"], ["mode", "mode", "temperature"]},
          {"Humidity Sensor", [], ["humidity"]}
        ] do
      [appliance] = Enum.filter(appliances, &(&1.name == name))

      assert Enum.sort(Enum.map(appliance.appliance_cells, & &1.type)) == types, name

      direct =
        appliance.appliance_commands
        |> Enum.filter(&is_nil(&1.appliance_cell_id))
        |> Enum.map(& &1.name)
        |> Enum.sort()

      assert direct == direct_names, name
    end
  end
end
