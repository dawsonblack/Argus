defmodule ArgusWeb.StewardInterfaceTest do
  use ArgusWeb.ConnCase
  import Phoenix.LiveViewTest
  alias Argus.Chat
  alias Argus.Homes
  alias Argus.DeviceCommunication.{CommandPipeline, ZigbeeWorker}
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

  test "chat retains shared authors, modalities, and persisted tool results", %{conn: conn} do
    {:ok, _} = Chat.create_message(%{
      sender: "Mel",
      modality: "spoken",
      text: "Hello from the kitchen"
    })

    {:ok, _} = Chat.create_message(%{
      sender: "assistant",
      modality: "typed",
      text: "I'm here.",
      thinking: "I should turn on the lamp.",
      tool_calls: [
        %{
          name: "control_appliance",
          arguments: %{
            "query" => "lamp",
            "action" => "on"
          },
          position: 0,
          result: %{
            "status" => "dispatched",
            "detail" => "Lamp · on"
          }
        },
        %{
          name: "read_appliance",
          arguments: %{
            "query" => "lamp",
            "property" => "power"
          },
          position: 1,
          result: %{
            "status" => "failed",
            "detail" => "The appliance did not respond."
          }
        }
      ]
    })

    {:ok, view, html} = live(conn, ~p"/chat")

    assert html =~ "Mel"
    assert html =~ "Voice transcription"
    assert html =~ "Originating node not recorded"
    assert html =~ "Argus"
    assert has_element?(view, ".from-argus .message-text", "I'm here.")
    assert html =~ "I should turn on the lamp."
    assert html =~ "Lamp · on"
    assert html =~ "Dispatched · Not yet confirmed"
    assert html =~ "The appliance did not respond."
    assert html =~ "Could not execute"

    {:ok, _refreshed_view, refreshed_html} = live(conn, ~p"/chat")

    assert refreshed_html =~ "I should turn on the lamp."
    assert refreshed_html =~ "Dispatched · Not yet confirmed"
    assert refreshed_html =~ "Could not execute"

    html =
      view
      |> form("#conversation-filters", %{
        query: "",
        modality: "spoken",
        sender: "all"
      })
      |> render_change()

    assert html =~ "Hello from the kitchen"
    refute html =~ "Lamp · on"
  end

  test "chat displays persisted acknowledged, completed, timeout and unknown outcomes", %{conn: conn} do
    calls =
      [
        {"control_appliance", "acknowledged", "Kitchen · Lamp · on"},
        {"read_appliance", "finished", "Kitchen · Lamp · power · on"},
        {"evaluate_math", "finished", "42"},
        {"control_appliance", "timed_out", "No write acknowledgment received"},
        {"control_appliance", "unavailable", "No matching tool implementation."},
        {"legacy_tool", nil, nil}
      ]
      |> Enum.with_index()
      |> Enum.map(fn {{name, status, detail}, position} ->
        %{
          name: name,
          arguments: %{"appliance_name" => "Lamp"},
          position: position,
          result: if(status, do: %{"status" => status, "detail" => detail}, else: nil)
        }
      end)

    {:ok, _} = Chat.create_message(%{sender: "assistant", modality: "typed", text: "Tool outcomes", tool_calls: calls})
    {:ok, view, _} = live(conn, ~p"/chat")
    assert has_element?(view, ".tool-acknowledged .tool-result", "Acknowledged · State not verified")
    assert has_element?(view, ".tool-finished .tool-result", "Finished")
    assert has_element?(view, ".tool-timed_out .tool-result", "Timed out")
    assert has_element?(view, ".tool-unavailable .tool-result", "Not implemented")
    assert has_element?(view, ".tool-unknown .tool-result", "Outcome unknown")
    refute has_element?(view, ".tool-acknowledged .tool-result", "Dispatched")
    assert render(view) =~ "42"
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

        :ok = Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(appliance.mac_address))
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

  test "Zigbee reads and reports update power across address casing", %{conn: conn} do
    {:ok, home} = Homes.create_home(%{name: "Test residence", address: "Test address"})
    {:ok, space} = Homes.create_space(home, %{name: "Kitchen"})
    {:ok, appliance} = Homes.create_appliance(space, %{
      name: "Coffee station light",
      mac_address: "AA:BB:CC:DD:EE:FF:00:11",
      protocol: "zigbee",
      type: :switch
    })

    {:ok, _} = Homes.create_appliance_command(appliance, %{
      name: "power",
      command_type: "read",
      endpoint: 1,
      cluster: 6,
      attribute: 0,
      command: [["lookup", [[0, "off"], [1, "on"]]]]
    })

    for {name, command} <- [{"on", 1}, {"off", 0}] do
      {:ok, _} = Homes.create_appliance_command(appliance, %{
        name: name,
        command_type: "write",
        endpoint: 1,
        cluster: 6,
        command: [["static", command]]
      })
    end

    topic = CommandPipeline.appliance_topic(appliance.mac_address)
    :ok = Phoenix.PubSub.subscribe(Argus.PubSub, topic)
    {:ok, view, html} = live(conn, ~p"/homes/#{home.slug}/#{space.slug}")
    assert html =~ "Unknown"

    assert_receive {:send_command, %{command_type: "read", command: 0, endpoint: 1, cluster: 6, mac_address: address}}
    assert address == appliance.mac_address

    state = %{
      "mac_address" => String.downcase(address),
      "endpoint" => 1,
      "cluster" => 6,
      "data" => %{"attribute" => 0, "value" => 0}
    }

    assert render_after_zigbee_report(view, state) =~ "Last reported: Off"

    view |> element("#appliance-#{appliance.slug} button[phx-value-power='on']") |> render_click()
    assert render(view) =~ "On requested"

    assert render_after_zigbee_report(view, state) =~ "On requested"

    state = put_in(state, ["data", "value"], 1)
    html = render_after_zigbee_report(view, state)
    assert html =~ "Last reported: On"
    refute html =~ "On requested"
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
  defp render_after_zigbee_report(view, report) do
    ZigbeeWorker.handle_daemon_info(%{"state_update" => report}, %{})
    # SpaceLive queues a separate component update when it receives a report.
    :sys.get_state(view.pid)
    render(view)
  end
end
