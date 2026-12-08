defmodule ArgusWeb.StewardInterfaceTest do
  use ArgusWeb.ConnCase
  import Phoenix.LiveViewTest
  alias Argus.Chat
  alias Argus.Homes
  alias ArgusWeb.ApplianceControls
  alias ArgusWeb.StewardComponents

  test "home and space pages retain navigation and management actions", %{conn: conn} do
    {:ok, home} = Homes.create_home(%{name: "Test residence", address: "Test address"})
    {:ok, space} = Homes.create_space(home, %{name: "Living room"})
    {:ok, index, html} = live(conn, ~p"/homes")
    assert html =~ home.name
    assert has_element?(index, "a[href='/homes/#{home.slug}']")
    assert has_element?(index, "button[phx-click='show_home_form']")
    {:ok, home_view, html} = live(conn, ~p"/homes/#{home.slug}")
    assert html =~ space.name
    assert has_element?(home_view, "button[phx-click='show_settings']")
    assert has_element?(home_view, "button[phx-click='show_add_form']")
    {:ok, space_view, html} = live(conn, ~p"/homes/#{home.slug}/#{space.slug}")
    assert html =~ "Add an appliance"
    assert has_element?(space_view, "button[phx-click='show_settings']")
  end

  test "chat retains shared authors, modalities, and renders live tool results", %{conn: conn} do
    {:ok, _} = Chat.create_message(%{sender: "Mel", modality: "spoken", text: "Hello from the kitchen"})
    {:ok, _} = Chat.create_message(%{sender: "assistant", modality: "typed", text: "I'm here."})
    {:ok, view, html} = live(conn, ~p"/chat")
    assert html =~ "Mel"
    assert html =~ "Voice transcription"
    assert html =~ "Originating node not recorded"
    assert html =~ "Argus"
    send(view.pid, {:assistant_tool, %{id: 1, title: "Appliance control", time: DateTime.utc_now(), status: :dispatched, detail: "Lamp · on"}})
    assert render(view) =~ "Dispatched · Not yet confirmed"
    html = view |> form("#conversation-filters", %{query: "", modality: "spoken", sender: "all"}) |> render_change()
    assert html =~ "Hello from the kitchen"
    refute html =~ "Lamp · on"
  end

  test "power buttons dispatch on and off for both switch types", %{conn: conn} do
    {:ok, home} = Homes.create_home(%{name: "Test residence", address: "Test address"})
    {:ok, space} = Homes.create_space(home, %{name: "Living room"})

    appliances =
      for type <- [:switch, :switch_slider] do
        name = Atom.to_string(type)

        {:ok, appliance} =
          Homes.create_appliance(space, %{name: name, mac_address: name, protocol: "zigbee", type: type})

        for power <- ["on", "off"] do
          {:ok, _} =
            Homes.create_appliance_command(appliance, %{
              name: power,
              command_type: "write",
              command: [["static", power]],
              cluster: 6,
              endpoint: 1
            })
        end

        :ok = Phoenix.PubSub.subscribe(Argus.PubSub, "appliance:#{appliance.mac_address}")
        appliance
      end

    {:ok, view, _html} = live(conn, ~p"/homes/#{home.slug}/#{space.slug}")

    for appliance <- appliances, power <- ["on", "off"] do
      button = "#appliance-#{appliance.slug} button[phx-value-power='#{power}']"
      view |> element(button) |> render_click(%{"value" => ""})

      assert_receive {:send_command, %{mac_address: mac_address, command: ^power}}
      assert mac_address == appliance.mac_address
      assert has_element?(view, button <> ~s([aria-pressed="true"]))
    end
  end

  test "power component does not display unknown as off or a request as confirmed" do
    appliance = %{name: "Lamp", protocol: "zigbee", type: :switch, appliance_commands: [%{name: "on", command_type: "write"}, %{name: "off", command_type: "write"}]}
    attrs = %{appliance: appliance, power: nil, requested_power: nil, myself: %Phoenix.LiveComponent.CID{cid: 1}}
    html = render_component(&ApplianceControls.power_controls/1, attrs)
    assert html =~ "Unknown"
    refute html =~ "aria-pressed=\"true\""
    html = render_component(&ApplianceControls.power_controls/1, %{attrs | power: "off", requested_power: "on"})
    assert html =~ "On requested"
    assert html =~ "Last reported: Off"
    refute ApplianceControls.has_command?([%{name: "on", command_type: "read"}], "on")
    assert StewardComponents.space_icon("Living room") == "sofa"
  end
end
