# Script for populating the database. You can run it as:
#
#     mix run priv/repo/home_seeds.exs
#
# Inside the script, you can read and write to any of your
# repositories directly:
#
#     Argus.Repo.insert!(%Argus.SomeSchema{})
#
# We recommend using the bang functions (`insert!`, `update!`
# and so on) as they will fail if something goes wrong.
alias Argus.Homes
alias Argus.Repo

Repo.query!("TRUNCATE TABLE homes, spaces, appliances, appliance_commands RESTART IDENTITY CASCADE")

Homes.create_home(%{name: "House", address: "shouldn't put the new address on github"})

home = Homes.get_home_by_slug("house")
Homes.create_space(home, %{name: "Bedroom"})
Homes.create_space(home, %{name: "Kitchen"})
Homes.create_space(home, %{name: "Living Room"})
Homes.create_space(home, %{name: "Dining Room"})

bedroom = Homes.get_space_by_slug(home, "bedroom")
kitchen = Homes.get_space_by_slug(home, "kitchen")
living_room = Homes.get_space_by_slug(home, "living-room")
dining_room = Homes.get_space_by_slug(home, "dining-room")

#CHANGEME
Homes.create_appliance(bedroom, %{name: "Noise Maker", mac_address: "E0:E2:E6:6D:A8:CA", protocol: "bluetooth", type: :switch_slider}) #windows
#Homes.create_appliance(bedroom, %{name: "Noise Maker", mac_address: "BA38DF23-BA87-3204-BF7C-F63DCFDBBB1F", protocol: "bluetooth", type: :switch_slider}) #mac

Homes.create_appliance(kitchen, %{name: "Coffee Station Light", mac_address: "A4:C1:38:1E:8F:15:31:64", protocol: "zigbee", type: :switch})
Homes.create_appliance(kitchen, %{name: "Kitchen Island Lights", mac_address: "A4:C1:38:50:45:C3:24:77", protocol: "zigbee", type: :switch})

Homes.create_appliance(living_room, %{
  name: "Chandelier Light",
  mac_address: "04:CD:15:FF:FE:7B:F0:C8",
  protocol: "zigbee",
  type: :switch_slider
})

Homes.create_appliance(dining_room, %{
  name: "Ceiling Lights",
  mac_address: "04:CD:15:FF:FE:CF:39:5C",
  protocol: "zigbee",
  type: :switch_slider
})

noise_maker = Homes.get_appliance_by_slug(bedroom, "noise-maker")
coffee_station_light = Homes.get_appliance_by_slug(kitchen, "coffee-station-light")
island_lights = Homes.get_appliance_by_slug(kitchen, "kitchen-island-lights")
chandelier_light = Homes.get_appliance_by_slug(living_room, "chandelier-light")
dining_room_light = Homes.get_appliance_by_slug(dining_room, "ceiling-lights")

Homes.create_appliance_command(noise_maker,
      %{name: "handshake",
      command_type: "lifecycle",
      uuid: "90759319-1668-44da-9ef3-492d593bd1e5",
      command: [["static", [0x06, 0xE0, 0xE2, 0xE6, 0x6D, 0xA8, 0xC8, 0xFF, 0xFF]]]})

Homes.create_appliance_command(noise_maker,
      %{name: "on",
      command_type: "write",
      uuid: "90759319-1668-44da-9ef3-492d593bd1e5",
      command: [["static", [0x02, 0x01]]]})

Homes.create_appliance_command(noise_maker,
      %{name: "off",
      command_type: "write",
      uuid: "90759319-1668-44da-9ef3-492d593bd1e5",
      command: [["static", [0x02, 0x00]]]})

Homes.create_appliance_command(noise_maker,
      %{name: "volume",
      command_type: "write",
      uuid: "90759319-1668-44da-9ef3-492d593bd1e5",
      command: [["min", 100],
                ["max", 10],
                ["reverse", 0x01]]})

Homes.create_appliance_command(noise_maker,
      %{name: "on",
      command_type: "read",
      uuid: "80c37f00-cc16-11e4-8830-0800200c9a66",
      command: [["charat", 3],
                ["int", 10],
                ["eq", 1],
                ["ifelse", "on", "off"]]})

Homes.create_appliance_command(noise_maker,
      %{name: "off",
      command_type: "read",
      uuid: "80c37f00-cc16-11e4-8830-0800200c9a66",
      command: [["charat", 3],
                ["int", 10],
                ["eq", 1],
                ["ifelse", "on", "off"]]})

Homes.create_appliance_command(noise_maker,
      %{name: "power",
      command_type: "read",
      uuid: "80c37f00-cc16-11e4-8830-0800200c9a66",
      command: [["charat", 3],
                ["int", 10],
                ["eq", 1],
                ["ifelse", "on", "off"]]})

Homes.create_appliance_command(noise_maker,
      %{name: "volume",
      command_type: "read",
      uuid: "80c37f00-cc16-11e4-8830-0800200c9a66",
      command: [["substr", 0, 2],
                ["int", 16]]})



for light <- [coffee_station_light, island_lights, chandelier_light, dining_room_light] do
  Homes.create_appliance_command(light,
      %{name: "on",
      command_type: "write",
      cluster: 6,
      endpoint: 1,
      command: [["static", 0x01]]})

  Homes.create_appliance_command(light,
      %{name: "off",
      command_type: "write",
      cluster: 6,
      endpoint: 1,
      command: [["static", 0x00]]})

  Homes.create_appliance_command(light,
      %{name: "toggle",
      command_type: "write",
      cluster: 6,
      endpoint: 1,
      command: [["static", 0x02]]})

  Homes.create_appliance_command(light,
      %{name: "power",
      command_type: "read",
      cluster: 6,
      endpoint: 1,
      attribute: 0x0000,
      command: [["lookup", [[0, "off"], [1, "on"], [false, "off"], [true, "on"]]]]})
end

for light <- [chandelier_light, dining_room_light] do
      Homes.create_appliance_command(light, %{
      name: "brightness",
      command_type: "read",
      cluster: 8,
      endpoint: 1,
      attribute: 0x0000,
      command: [
      ["mul", 100],
      ["add", 127],
      ["div", 254]
      ]
      })

      Homes.create_appliance_command(light, %{
      name: "brightness",
      command_type: "write",
      cluster: 8,
      endpoint: 1,
      command: [
      ["max", 0],
      ["min", 100],
      ["mul", 254],
      ["add", 50],
      ["div", 100],
      ["list", 0],
      ["prepend", [0x04]]
      ]
      })
end


#80C37F00-CC16-11E4-8830-0800200C9A66
# for iex:

# alias Argus.Homes
# home = Homes.get_home_by_slug("house")
# bedroom = Homes.get_space_by_slug(home, "bedroom")
# appliance = Homes.get_appliance_by_slug(bedroom, "noise-maker")
# Argus.DeviceCommunication.CommandPipeline.send_command(appliance, "on")


# If you need to reset the database THIS RESETS EVERYTHING ALL MESSAGES AND APPLIANCES AND HOMES:

# mix ecto.drop
# mix ecto.create
# mix ecto.migrate
# MIX_ENV=test mix ecto.drop
# MIX_ENV=test mix ecto.create
# MIX_ENV=test mix ecto.migrate

# to log into database do: psql -U postgres -d argus_dev

# If you remake the database you need to comment out device supervisor in application.ex, otherwise seeds will crash but this comment might can be deleted because I don't think that's a problem anymore
