# Run with:
# mix run --no-start priv/repo/simulated_home_seeds.exs
#
# WARNING: Replaces all existing homes, spaces, appliances, and commands.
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
    {"Lights", :slider}
  ]},
  {"Foyer", [
    {"Front Door Deadbolt", :switch},
    {"Chandelier", :switch}
  ]},
  {"Garage", [
    {"Dawson's Door", :switch},
    {"Mel's Door", :switch},
    {"Light", :switch}
  ]},
  {"Gym", [
    {"Speakers", :bluetooth_slider},
    {"Lights", :slider}
  ]},
  {"Theater", [
    {"Screen", :switch},
    {"Projector", :switch},
    {"Lights", :slider}
  ]},
  {"Wine Cellar", [
    {"Lights", :slider}
  ]}
]

create_command = fn appliance, name, type, pipeline, metadata ->
  {:ok, _} =
    Homes.create_appliance_command(
      appliance,
      Map.merge(
        %{
          name: name,
          command_type: type,
          command: pipeline
        },
        metadata
      )
    )
end

create_zigbee_commands = fn appliance, slider? ->
  # All simulated switches use on/off for compatibility
  # with the current appliance UI, including doors and locks.
  for {name, value} <- [
    {"on", 0x01},
    {"off", 0x00},
    {"toggle", 0x02}
  ] do
    create_command.(
      appliance, name, "write",
      [["static", value]],
      %{cluster: 6, endpoint: 1}
    )
  end

  create_command.(
    appliance, "power", "read",
    [["lookup", [
      [0, "off"],
      [1, "on"],
      [false, "off"],
      [true, "on"]
    ]]],
    %{cluster: 6, endpoint: 1, attribute: 0x0000}
  )

  if slider? do
    create_command.(
      appliance, "brightness", "read",
      [
        ["mul", 100],
        ["add", 127],
        ["div", 254]
      ],
      %{cluster: 8, endpoint: 1, attribute: 0x0000}
    )

    create_command.(
      appliance, "brightness", "write",
      [
        ["max", 0],
        ["min", 100],
        ["mul", 254],
        ["add", 50],
        ["div", 100],
        ["list", 0],
        ["prepend", [0x04]]
      ],
      %{cluster: 8, endpoint: 1}
    )
  end
end

create_bluetooth_commands = fn appliance ->
  write_uuid = %{uuid: "00000000-0000-4000-8000-000000000001"}
  read_uuid = %{uuid: "00000000-0000-4000-8000-000000000002"}

  create_command.(
    appliance, "on", "write",
    [["static", [0x02, 0x01]]],
    write_uuid
  )

  create_command.(
    appliance, "off", "write",
    [["static", [0x02, 0x00]]],
    write_uuid
  )

  create_command.(
    appliance, "volume", "write",
    [
      ["max", 0],
      ["min", 100],
      ["reverse", 0x01]
    ],
    write_uuid
  )

  create_command.(
    appliance, "power", "read",
    [
      ["charat", 3],
      ["int", 10],
      ["eq", 1],
      ["ifelse", "on", "off"]
    ],
    read_uuid
  )

  create_command.(
    appliance, "volume", "read",
    [
      ["substr", 0, 2],
      ["int", 16]
    ],
    read_uuid
  )
end

{:ok, :ok} =
  Repo.transaction(fn ->
    Repo.query!("""
    TRUNCATE TABLE homes, spaces, appliances, appliance_commands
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
          protocol: if(bluetooth?, do: "bluetooth", else: "zigbee"),
          type: if(profile == :switch, do: :switch, else: :switch_slider)
        })

      if bluetooth? do
        create_bluetooth_commands.(appliance)
      else
        create_zigbee_commands.(appliance, profile == :slider)
      end
    end

    :ok
  end)
