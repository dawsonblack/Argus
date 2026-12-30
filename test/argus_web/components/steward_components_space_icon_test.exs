defmodule ArgusWeb.StewardComponentsSpaceIconTest do
  use ExUnit.Case, async: true

  alias ArgusWeb.StewardComponents

  test "dedicated space categories use their own icons" do
    for {name, icon} <- [
          {"Dining Room", "dining"},
          {"Library", "library"},
          {"Reading Room", "library"},
          {"Study", "library"},
          {"Home Theater", "theater"},
          {"Home Theatre", "theater"},
          {"Media Room", "theater"},
          {"Movie Room", "theater"},
          {"TV Room", "theater"},
          {"TV", "theater"},
          {"Foyer", "foyer"},
          {"Entryway", "foyer"},
          {"Mudroom", "foyer"},
          {"Mud Room", "foyer"},
          {"Laundry Room", "laundry"},
          {"Wine Cellar", "wine-cellar"},
          {"Wine Room", "wine-cellar"}
        ] do
      assert StewardComponents.space_icon(name) == icon, name
    end
  end

  test "functional categories take precedence over guest and bed" do
    for {name, icon} <- [
          {"Guest Bathroom", "water"},
          {"Guest Laundry Room", "laundry"},
          {"Guest Study", "library"},
          {"Guest TV Room", "theater"},
          {"Guest Entryway", "foyer"},
          {"Guest Dining Room", "dining"},
          {"Guest Wine Cellar", "wine-cellar"},
          {"Family Media Room", "theater"},
          {"Garden Flower Bed", "leaf"},
          {"Kitchen Dining Room", "dining"},
          {"Office Study", "library"},
          {"Guest Bedroom", "bed"},
          {"Guest Room", "bed"}
        ] do
      assert StewardComponents.space_icon(name) == icon, name
    end
  end

  test "existing categories and fallback remain available" do
    for {name, icon} <- [
          {"Kitchen", "kitchen"},
          {"Living Room", "sofa"},
          {"Master Bathroom", "water"},
          {"Office", "desk"},
          {"Gym", "gym"},
          {"Patio", "leaf"},
          {"Garage", "garage"},
          {"Bedroom", "bed"},
          {"Upstairs Hallway", "space"},
          {"Immediately", "space"},
          {"Miscellaneous", "space"},
          {nil, "space"}
        ] do
      assert StewardComponents.space_icon(name) == icon, inspect(name)
    end
  end

  test "space names are case-insensitive and support separators" do
    assert StewardComponents.space_icon("GUEST TV-ROOM") == "theater"
    assert StewardComponents.space_icon("Wine_Cellar") == "wine-cellar"
    assert StewardComponents.space_icon("Reading-Room") == "library"
  end
end
