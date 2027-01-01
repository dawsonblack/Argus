defmodule Argus.LimitCaseSimulatedHomeSeeds do
  alias Argus.Homes

  @rooms [
    {"Master Bedroom",
     [
       {"Noise Maker", :noise_maker},
       {"Lamp", :switch},
       {"Ceiling Lights", :brightness},
       {"BedJet", :bedjet},
       {"Left Bedside Lamp", :switch},
       {"Right Bedside Lamp", :switch},
       {"Blackout Blinds", :blinds},
       {"Temperature Sensor", :temperature_sensor}
     ]},
    {"Master Bathroom",
     [
       {"Vanity Lights", :brightness},
       {"Shower Fan", :switch},
       {"Ceiling Lights", :brightness},
       {"Heated Towel Rail", :switch},
       {"Humidity Sensor", :humidity_sensor}
     ]},
    {"Guest Bathroom",
     [
       {"Shower Fan", :switch},
       {"Vanity Lights", :brightness},
       {"Ceiling Lights", :switch},
       {"Leak Sensor", :leak_sensor}
     ]},
    {"Mel's Office",
     [
       {"Lights", :brightness},
       {"Ceiling Fan", :speed},
       {"Desk Lamp", :switch},
       {"Desk Light Strip", :color},
       {"Monitor Outlet", :switch},
       {"Window Blinds", :blinds}
     ]},
    {"Living Room",
     [
       {"Chandelier Lights", :brightness},
       {"Lamp", :switch},
       {"Floor Lamp", :brightness},
       {"Accent Lights", :color},
       {"TV", :switch},
       {"Soundbar", :volume},
       {"Window Blinds", :blinds},
       {"Ceiling Fan", :speed}
     ]},
    {"Kitchen",
     [
       {"Coffee Station Lights", :switch},
       {"Espresso Machine", :switch},
       {"Island Lights", :switch},
       {"Under Cabinet Lights", :brightness},
       {"Ceiling Lights", :brightness},
       {"Sink Light", :switch},
       {"Pantry Lights", :switch},
       {"Range Hood Fan", :speed},
       {"Kettle Outlet", :switch},
       {"Leak Sensor", :leak_sensor}
     ]},
    {"Dining Room",
     [
       {"Lights", :brightness},
       {"Chandelier Lights", :brightness},
       {"Sideboard Lamp", :switch},
       {"Window Blinds", :blinds},
       {"Accent Lights", :brightness}
     ]},
    {"Library",
     [
       {"Lamp", :switch},
       {"Wall Lights", :brightness},
       {"Reading Lamp", :brightness},
       {"Bookshelf Lights", :switch},
       {"Window Blinds", :blinds}
     ]},
    {"Foyer",
     [
       {"Chandelier Light", :brightness},
       {"Wall Lights", :brightness},
       {"Front Door", :lock},
       {"Entry Lamp", :switch},
       {"Motion Sensor", :motion_sensor}
     ]},
    {"Dawson's Office",
     [
       {"Lights", :brightness},
       {"Ceiling Fan", :speed},
       {"Desk Lamp", :switch},
       {"Desk Light Strip", :color},
       {"Monitor Outlet", :switch},
       {"Window Blinds", :blinds}
     ]},
    {"Garage",
     [
       {"Light", :switch},
       {"Dawson's Door", :binary_position},
       {"Mel's Door", :binary_position},
       {"Workbench Light", :switch},
       {"Freezer Outlet", :switch},
       {"Motion Sensor", :motion_sensor}
     ]},
    {"Gym",
     [
       {"Speakers", :volume},
       {"Lights", :brightness},
       {"Ceiling Fan", :speed},
       {"Treadmill Outlet", :switch},
       {"Air Purifier", :speed}
     ]},
    {"Theater",
     [
       {"Lights", :brightness},
       {"Projector", :switch},
       {"Screen", :screen},
       {"Speakers", :volume},
       {"Wall Lights", :brightness},
       {"Step Lights", :switch},
       {"Accent Lights", :color}
     ]},
    {"Basement Bathroom",
     [
       {"Shower Fan", :switch},
       {"Vanity Lights", :brightness},
       {"Ceiling Lights", :switch},
       {"Leak Sensor", :leak_sensor}
     ]},
    {"Guest Bedroom",
     [
       {"Lights", :brightness},
       {"Lamp", :switch},
       {"Ceiling Fan", :speed},
       {"Window Blinds", :blinds},
       {"Temperature Sensor", :temperature_sensor}
     ]},
    {"Laundry Room",
     [
       {"Lights", :switch},
       {"Washer Outlet", :switch},
       {"Dryer Outlet", :switch},
       {"Leak Sensor", :leak_sensor}
     ]},
    {"Front Porch",
     [
       {"Porch Light", :switch},
       {"Wall Lights", :switch},
       {"Motion Sensor", :motion_sensor}
     ]},
    {"Upstairs Hallway",
     [
       {"Lights", :brightness},
       {"Motion Sensor", :motion_sensor}
     ]}
  ]

  @whole_home [
    {"Thermostat", :thermostat},
    {"Main Water Valve", :binary_position}
  ]

  def seed! do
    entries =
      Enum.flat_map(@rooms, fn {room, devices} ->
        Enum.map(devices, fn {name, profile} ->
          {room, name, profile}
        end)
      end) ++
        Enum.map(@whole_home, fn {name, profile} ->
          {nil, name, profile}
        end)

    100 = length(entries)

    {:ok, home} =
      Homes.create_home(%{name: "House", address: "Simulated house"})

    spaces =
      Map.new(@rooms, fn {name, _devices} ->
        {:ok, space} = Homes.create_space(home, %{name: name})
        {name, space}
      end)

    for {{room, name, profile}, index} <- Enum.with_index(entries, 1) do
      parent = if is_nil(room), do: home, else: Map.fetch!(spaces, room)

      {:ok, appliance} =
        Homes.create_appliance(parent, %{
          name: name,
          mac_address: "simulated-#{index}",
          protocol: protocol(profile)
        })

      add_commands(appliance, profile)
    end

    home
  end

  defp protocol(profile) when profile in [:noise_maker, :bedjet], do: "bluetooth"
  defp protocol(_profile), do: "zigbee"

  defp command(name, type, pipeline, metadata) do
    Map.merge(%{name: name, command_type: type, command: pipeline}, metadata)
  end

  defp direct_command(appliance, attrs) do
    {:ok, _} = Homes.create_appliance_command(appliance, attrs)
  end

  defp cell(appliance, type, commands) do
    commands =
      Enum.map(commands, fn {role, attrs} -> Map.put(attrs, :role, Atom.to_string(role)) end)

    {:ok, _} = Homes.create_appliance_cell(appliance, %{type: type}, commands)
  end

  defp read(name, cluster, attribute, pipeline) do
    command(name, "read", pipeline, %{cluster: cluster, endpoint: 1, attribute: attribute})
  end

  defp write(name, cluster, pipeline) do
    command(name, "write", pipeline, %{cluster: cluster, endpoint: 1})
  end

  defp power(appliance) do
    cell(appliance, "switch",
      activate: write("on", 6, [["static", 0x01]]),
      deactivate: write("off", 6, [["static", 0x00]]),
      activation_state: read("power", 6, 0, [
        ["lookup", [[0, "off"], [1, "on"], [false, "off"], [true, "on"]]]
      ])
    )
  end

  # Same percentage transformation as the real dimmer seeds. The speed and
  # volume profiles reuse it as a fictional continuous level interface.
  defp level(appliance, property) do
    cell(appliance, "slider",
      value: read(property, 8, 0, [["mul", 100], ["add", 127], ["div", 254]]),
      set_value: write(property, 8, [
        ["max", 0],
        ["min", 100],
        ["mul", 254],
        ["add", 50],
        ["div", 100],
        ["list", 0],
        ["prepend", [0x04]]
      ])
    )
  end

  # A synthetic numeric command. No claim of compatibility with real devices.
  defp numeric(appliance, name, cluster, attribute, command_id, min, max) do
    cell(appliance, "slider",
      value: read(name, cluster, attribute, []),
      set_value: write(name, cluster, [
        ["max", min],
        ["min", max],
        ["list"],
        ["prepend", [command_id]]
      ])
    )
  end

  # Convert a supported string to a synthetic command argument.
  # The multiplication rejects a missing lookup result before dispatch.
  defp enum_value(appliance, name, cluster, attribute, command_id, values) do
    direct_command(appliance, read(name, cluster, attribute, [
      ["lookup", Enum.map(values, fn {text, code} -> [code, text] end)]
    ]))

    direct_command(appliance, write(name, cluster, [
      ["lookup", Enum.map(values, fn {text, code} -> [text, code] end)],
      ["mul", 1],
      ["list"],
      ["prepend", [command_id]]
    ]))
  end

  defp add_commands(appliance, :switch), do: power(appliance)

  defp add_commands(appliance, :brightness) do
    power(appliance)
    level(appliance, "brightness")
  end

  defp add_commands(appliance, :color) do
    power(appliance)
    level(appliance, "brightness")

    # Fictional discrete color interface, not a real Zigbee color protocol.
    enum_value(appliance, "color", 0xFC00, 0, 1, [
      {"red", 1},
      {"yellow", 2},
      {"blue", 3},
      {"green", 4},
      {"white", 5}
    ])
  end

  defp add_commands(appliance, profile) when profile in [:speed, :volume] do
    power(appliance)
    level(appliance, Atom.to_string(profile))
  end

  # Window coverings and the theater screen use 0 = open/raised, 100 = closed/lowered.
  defp add_commands(appliance, profile) when profile in [:blinds, :screen] do
    direct_command(appliance, write("stop", 0x0102, [["static", 0x02]]))
    numeric(appliance, "position", 0x0102, 0x0008, 0x05, 0, 100)
  end

  # Garage doors and the water valve are binary position controls, not dimmers.
  defp add_commands(appliance, :binary_position) do
    cell(appliance, "switch",
      activate: write("open", 0xFC01, [["static", 0x01]]),
      deactivate: write("close", 0xFC01, [["static", 0x00]]),
      activation_state: read("position", 0xFC01, 0, [["lookup", [[0, "close"], [1, "open"]]]])
    )
  end

  # Lock state and physical door position are different properties.
  defp add_commands(appliance, :lock) do
    cell(appliance, "switch",
      activate: write("lock", 0x0101, [["static", 0x00]]),
      deactivate: write("unlock", 0x0101, [["static", 0x01]]),
      activation_state: read("lock_state", 0x0101, 0, [["lookup", [[1, "lock"], [2, "unlock"]]]])
    )

    direct_command(appliance, read("door_state", 0xFC02, 0, [["lookup", [[0, "closed"], [1, "open"]]]]))
  end

  defp add_commands(appliance, :temperature_sensor) do
    direct_command(appliance, read("temperature", 0x0402, 0, [["div", 100]]))
  end

  defp add_commands(appliance, :humidity_sensor) do
    direct_command(appliance, read("humidity", 0x0405, 0, [["div", 100]]))
  end

  defp add_commands(appliance, :motion_sensor) do
    direct_command(appliance, read("motion", 0x0406, 0, [["lookup", [[0, "clear"], [1, "detected"]]]]))
  end

  defp add_commands(appliance, :leak_sensor) do
    direct_command(appliance, read("leak", 0xFC03, 0, [["lookup", [[0, "dry"], [1, "wet"]]]]))
  end

  defp add_commands(appliance, :thermostat) do
    direct_command(appliance, read("temperature", 0x0402, 0, [["div", 100]]))
    numeric(appliance, "target_temperature", 0xFC04, 0, 1, 16, 30)

    enum_value(appliance, "mode", 0xFC04, 1, 2, [
      {"off", 0},
      {"heat", 1},
      {"cool", 2},
      {"auto", 3}
    ])
  end

  defp add_commands(appliance, :noise_maker) do
    write_uuid = %{uuid: "90759319-1668-44da-9ef3-492d593bd1e5"}
    read_uuid = %{uuid: "80c37f00-cc16-11e4-8830-0800200c9a66"}

    # Retain the real noise maker's pipeline shape, with a dummy handshake.
    direct_command(appliance, command("handshake", "lifecycle",
      [["static", [0x06, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF]]], write_uuid))

    cell(appliance, "switch",
      activate: command("on", "write", [["static", [0x02, 0x01]]], write_uuid),
      deactivate: command("off", "write", [["static", [0x02, 0x00]]], write_uuid),
      activation_state: command("power", "read",
        [["charat", 3], ["int", 10], ["eq", 1], ["ifelse", "on", "off"]], read_uuid)
    )

    cell(appliance, "slider",
      set_value: command("volume", "write",
        [["min", 100], ["max", 10], ["reverse", 0x01]], write_uuid),
      value: command("volume", "read", [["substr", 0, 2], ["int", 16]], read_uuid)
    )
  end

  # The BedJet profile uses invented characteristics and encodings for
  # multiple independent properties. Temperatures are simulated in Celsius.
  defp add_commands(appliance, :bedjet) do
    write_uuid = %{uuid: "00000000-0000-4000-8000-000000000001"}
    power_uuid = %{uuid: "00000000-0000-4000-8000-000000000002"}
    temperature_uuid = %{uuid: "00000000-0000-4000-8000-000000000003"}
    speed_uuid = %{uuid: "00000000-0000-4000-8000-000000000004"}
    mode_uuid = %{uuid: "00000000-0000-4000-8000-000000000005"}
    modes = [{"cool", 0}, {"heat", 1}, {"dry", 2}]

    direct_command(appliance, command("handshake", "lifecycle", [["static", [0]]], write_uuid))

    cell(appliance, "switch",
      activate: command("on", "write", [["static", [1, 1]]], write_uuid),
      deactivate: command("off", "write", [["static", [1, 0]]], write_uuid),
      activation_state: command("power", "read", [["lookup", [[0, "off"], [1, "on"]]]], power_uuid)
    )

    cell(appliance, "slider",
      set_value: command("temperature", "write",
        [["max", 18], ["min", 40], ["reverse", 2]], write_uuid),
      value: command("temperature", "read", [], temperature_uuid)
    )

    cell(appliance, "slider",
      set_value: command("fan_speed", "write",
        [["max", 0], ["min", 100], ["reverse", 3]], write_uuid),
      value: command("fan_speed", "read", [], speed_uuid)
    )

    direct_command(appliance, command("mode", "write", [
      ["lookup", Enum.map(modes, fn {text, code} -> [text, code] end)],
      ["mul", 1],
      ["reverse", 4]
    ], write_uuid))

    direct_command(appliance, command("mode", "read", [
      ["lookup", Enum.map(modes, fn {text, code} -> [code, text] end)]
    ], mode_uuid))
  end
end
