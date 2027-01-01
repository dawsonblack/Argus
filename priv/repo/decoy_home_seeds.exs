# Run with:
# mix run --no-start priv/repo/decoy_home_seeds.exs
#
# WARNING: Replaces all existing homes, spaces, appliances, cells, and commands.
# All device addresses and Bluetooth UUIDs below are synthetic.
# Devices will not report actual states without simulated responses.

alias Argus.Homes
alias Argus.Repo

Application.put_env(:argus, :start_device_workers, false)
{:ok, _} = Application.ensure_all_started(:argus)

rooms = [
  {"Master Bedroom", [
    {"Ceiling Lights", :switch},
    {"Lamp", :switch},
    {"Noise Maker", :bluetooth_slider}
  ]},
  {"Master Bathroom", [
    {"Vanity Lights", :slider},
    {"Shower Fan", :switch}
  ]},
  {"Guest Bathroom", [
    {"Shower Fan", :switch}
  ]},
  {"Kitchen", [
    {"Espresso Machine", :switch},
    {"Coffee Station Lights", :switch},
    {"Island Lights", :switch}
  ]},
  {"Dining Room", [
    {"Ceiling Lights", :slider}
  ]},
  {"Living Room", [
    {"Chandelier", :slider}
  ]},
  {"Laundry", [
    {"Lights", :switch}
  ]},
  {"Library", [
    {"Wall Sconces", :slider}
  ]},
  {"Dawson's Office", [
    {"Lights", :slider},
    {"Ceiling Fan", :fan_speed}
  ]},
  {"Foyer", [
    {"Front Door Deadbolt", :lock},
    {"Chandelier", :switch}
  ]},
  {"Garage", [
    {"Dawson's Door", :door},
    {"Mel's Door", :door},
    {"Light", :switch}
  ]},
  {"Gym", [
    {"Speakers", :bluetooth_slider},
    {"Lights", :slider}
  ]},
  {"Theater", [
    {"Screen", :slider_only},
    {"Projector", :switch},
    {"Lights", :slider}
  ]},
  {"Wine Cellar", [
    {"Lights", :slider}
  ]},
  {"Utility Room", [
    {"Dehumidifier", :dehumidifier},
    {"Main Water Valve", :valve},
    {"Vent Damper", :slider_only},
    {"Humidity Sensor", :humidity_sensor}
  ]}
]

command = fn name, type, role, pipeline, metadata ->
  Map.merge(%{name: name, command_type: type, role: role, command: pipeline}, metadata)
end

create_zigbee_cells = fn appliance, profile ->
  switches =
    case profile do
      :lock -> [{1, "lock", "unlock", "lock status"}]
      :door -> [{1, "open", "close", "door status"}]
      :valve -> [{1, "open", "close", "position"}]
      :dehumidifier -> [
        {1, "on", "off", "power"},
        {2, "enable", "disable", "continuous mode"}
      ]
      profile when profile in [:slider_only, :humidity_sensor] -> []
      _ -> [{1, "on", "off", "power"}]
    end

  level = %{cluster: 8, endpoint: 1}

  for {endpoint, active, inactive, state} <- switches do
    switch = %{cluster: 6, endpoint: endpoint}

    {:ok, _} =
      Homes.create_appliance_cell(appliance, %{type: "switch"}, [
        command.(active, "write", "activate", [["static", 0x01]], switch),
        command.(inactive, "write", "deactivate", [["static", 0x00]], switch),
        command.(
          state, "read", "activation_state",
          [["lookup", [[0, inactive], [1, active], [false, inactive], [true, active]]]],
          Map.put(switch, :attribute, 0x0000)
        )
      ])
  end

  if profile in [:slider, :slider_only, :fan_speed] do
    {property, action} =
      case profile do
        :slider_only -> {"position", 0x00}
        :fan_speed -> {"fan speed", 0x00}
        :slider -> {"brightness", 0x04}
      end

    {:ok, _} =
      Homes.create_appliance_cell(appliance, %{type: "slider"}, [
        command.(
          property, "read", "value",
          [["mul", 100], ["add", 127], ["div", 254]],
          Map.put(level, :attribute, 0x0000)
        ),
        command.(
          property, "write", "set_value",
          [
            ["max", 0],
            ["min", 100],
            ["mul", 254],
            ["add", 50],
            ["div", 100],
            ["list", 0],
            ["prepend", [action]]
          ],
          level
        )
      ])
  end

  if profile == :humidity_sensor do
    {:ok, _} =
      Homes.create_appliance_command(appliance, %{
        name: "humidity",
        command_type: "read",
        cluster: 0x0405,
        endpoint: 1,
        attribute: 0x0000,
        command: [["div", 100]]
      })

    {:ok, _} =
      Homes.create_appliance_command(appliance, %{
        name: "blank display",
        command_type: "write",
        cluster: 8,
        endpoint: 1,
        command: [["static", [0x00, [0, 0]]]]
      })
  end
end

create_bluetooth_cells = fn appliance ->
  write_uuid = %{uuid: "00000000-0000-4000-8000-000000000001"}
  read_uuid = %{uuid: "00000000-0000-4000-8000-000000000002"}

  {:ok, _} =
    Homes.create_appliance_cell(appliance, %{type: "switch"}, [
      command.("on", "write", "activate", [["static", [0x02, 0x01]]], write_uuid),
      command.("off", "write", "deactivate", [["static", [0x02, 0x00]]], write_uuid),
      command.(
        "power", "read", "activation_state",
        [["charat", 3], ["int", 10], ["eq", 1], ["ifelse", "on", "off"]],
        read_uuid
      )
    ])

  {:ok, _} =
    Homes.create_appliance_cell(appliance, %{type: "slider"}, [
      command.(
        "volume", "write", "set_value",
        [["max", 0], ["min", 100], ["reverse", 0x01]],
        write_uuid
      ),
      command.("volume", "read", "value", [["substr", 0, 2], ["int", 16]], read_uuid)
    ])
end

{:ok, :ok} =
  Repo.transaction(fn ->
    Repo.query!("""
    TRUNCATE TABLE homes, spaces, appliances, appliance_cells, appliance_commands
    RESTART IDENTITY CASCADE
    """)

    {:ok, home} =
      Homes.create_home(%{
        name: "House",
        address: "Simulated address"
      })

    entries =
      Enum.flat_map(rooms, fn {room_name, appliances} ->
        {:ok, space} = Homes.create_space(home, %{name: room_name})

        Enum.map(appliances, fn {name, profile} ->
          {space, name, profile}
        end)
      end)

    for {{space, name, profile}, index} <- Enum.with_index(entries, 1) do
      suffix =
        index
        |> Integer.to_string(16)
        |> String.upcase()
        |> String.pad_leading(2, "0")

      bluetooth? = profile == :bluetooth_slider

      mac_address =
        if bluetooth?,
          do: "02:00:00:00:00:#{suffix}",
          else: "02:00:00:00:00:00:00:#{suffix}"

      {:ok, appliance} =
        Homes.create_appliance(space, %{
          name: name,
          mac_address: mac_address,
          protocol: if(bluetooth?, do: "bluetooth", else: "zigbee")
        })

      if bluetooth? do
        create_bluetooth_cells.(appliance)
      else
        create_zigbee_cells.(appliance, profile)
      end
    end

    :ok
  end)
