defmodule ArgusWeb.StewardInterfaceTest do
  use ArgusWeb.ConnCase
  import Phoenix.LiveViewTest
  alias Argus.Chat
  alias Argus.Homes
  alias Argus.DeviceCommunication.{CommandPipeline, ZigbeeWorker}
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

    assert has_element?(view, "#conversation-filters input[name='query']")
    refute has_element?(view, "#conversation-filters select")

    html =
      view
      |> form("#conversation-filters", %{query: "KITCHEN"})
      |> render_change()

    assert html =~ "Hello from the kitchen"
    refute html =~ "Lamp · on"

    html =
      view
      |> form("#conversation-filters", %{query: "Lamp · on"})
      |> render_change()

    refute html =~ "Hello from the kitchen"
    assert html =~ "Lamp · on"

    html =
      view
      |> form("#conversation-filters", %{query: "no matching activity"})
      |> render_change()

    assert html =~ "No activity matches your search."

    html =
      view
      |> form("#conversation-filters", %{query: ""})
      |> render_change()

    assert html =~ "Hello from the kitchen"
    assert html =~ "Lamp · on"
  end

  test "chat uses the browser time zone for timestamps and day groups", %{conn: conn} do
    for {text, inserted_at} <- [
          {"Evening one", ~U[2026-01-01 23:30:00.000000Z]},
          {"Evening two", ~U[2026-01-02 02:30:00.000000Z]},
          {"Summer evening", ~U[2026-07-02 02:30:00.000000Z]}
        ] do
      {:ok, message} = Chat.create_message(%{sender: "Dawson", modality: "typed", text: text})
      message |> Ecto.Changeset.change(inserted_at: inserted_at) |> Argus.Repo.update!()
    end

    {:ok, view, html} =
      conn
      |> put_connect_params(%{"time_zone" => "America/New_York"})
      |> live(~p"/chat")

    assert has_element?(view, "time", "18:30 EST")
    assert has_element?(view, "time", "21:30 EST")
    assert has_element?(view, "time", "22:30 EDT")
    assert has_element?(view, ".day-divider", "Thursday, January 01, 2026")
    assert has_element?(view, ".day-divider", "Wednesday, July 01, 2026")
    refute has_element?(view, ".day-divider", "Friday, January 02, 2026")
    refute has_element?(view, ".day-divider", "Thursday, July 02, 2026")

    assert html |> Floki.parse_document!() |> Floki.find(".chat-day") |> length() == 2

    assert has_element?(view, ~s(time[datetime="2026-01-02 02:30:00.000000Z"]), "21:30 EST")
  end

  test "chat falls back to UTC when the browser time zone is invalid", %{conn: conn} do
    {:ok, message} = Chat.create_message(%{sender: "Dawson", modality: "typed", text: "UTC fallback"})
    message
    |> Ecto.Changeset.change(inserted_at: ~U[2026-01-02 02:30:00.000000Z])
    |> Argus.Repo.update!()

    {:ok, view, _html} =
      conn
      |> put_connect_params(%{"time_zone" => "Not/A_Real_Zone"})
      |> live(~p"/chat")

    assert has_element?(view, "time", "02:30 UTC")
    assert has_element?(view, ".day-divider", "Friday, January 02, 2026")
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

  test "switch cells use command names and independently track reports and requests", %{conn: conn} do
    {:ok, home} = Homes.create_home(%{name: "Test residence", address: "Test address"})
    {:ok, space} = Homes.create_space(home, %{name: "Living room"})
    {:ok, appliance} =
      Homes.create_appliance(space, %{
        name: "Fan",
        mac_address: "AA:BB:CC:DD:EE:FF:00:11",
        protocol: "zigbee"
      })

    first = switch_cell(appliance, 1, "on", "off", "power")
    second = switch_cell(appliance, 2, "on", "off", "power")
    lock = switch_cell(appliance, 3, "lock", "unlock", "lock status")

    :ok = Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(appliance.mac_address))
    {:ok, view, html} = live(conn, ~p"/homes/#{home.slug}/#{space.slug}")
    assert html =~ "Unknown"

    for endpoint <- [1, 2, 3] do
      assert_receive {:send_command, %{command_type: "read", command: 0, endpoint: ^endpoint, cluster: 6}}
    end

    first_on = "#switch-cell-#{first.id} button[phx-value-role='activate']"
    second_on = "#switch-cell-#{second.id} button[phx-value-role='activate']"

    card = "#appliance-#{appliance.slug}"
    assert has_element?(view, card <> " .device-icon-idle use[href='/images/argus-icons.svg#fan']")
    assert has_element?(view, card <> " .device-icon-active use[href='/images/argus-icons.svg#fan-active']")
    refute has_element?(view, card <> " .cell-active")

    view |> element(second_on) |> render_click()
    assert_receive {:send_command, %{endpoint: 2, cluster: 6, command: 1}}
    assert has_element?(view, second_on <> ~s([aria-pressed="true"]))
    assert has_element?(view, first_on <> ~s([aria-pressed="false"]))
    refute has_element?(view, "#switch-cell-#{second.id}.cell-active")
    refute has_element?(view, card <> " .cell-active")

    render_after_zigbee_report(view, report(appliance, 1, 6, 1))
    assert has_element?(view, first_on <> ~s([aria-pressed="true"]))
    assert has_element?(view, "#switch-cell-#{second.id} .state-pending", "On requested")

    render_after_zigbee_report(view, report(appliance, 2, 6, 0))
    assert has_element?(view, "#switch-cell-#{second.id} .state-pending", "On requested")

    render_after_zigbee_report(view, report(appliance, 2, 6, 1))
    refute has_element?(view, "#switch-cell-#{second.id} .state-pending")
    assert has_element?(view, "#switch-cell-#{first.id}.cell-active")
    assert has_element?(view, "#switch-cell-#{second.id}.cell-active")

    # An earlier matching report must not acknowledge a new request.
    view |> element(second_on) |> render_click()
    assert_receive {:send_command, %{endpoint: 2, cluster: 6, command: 1}}
    assert has_element?(view, "#switch-cell-#{second.id} .state-pending", "On requested")

    render_after_zigbee_report(view, report(appliance, 1, 6, 1))
    assert has_element?(view, "#switch-cell-#{second.id} .state-pending", "On requested")

    # A fresh report confirms it even when the value has not changed.
    render_after_zigbee_report(view, report(appliance, 2, 6, 1))
    refute has_element?(view, "#switch-cell-#{second.id} .state-pending")

    render_after_zigbee_report(view, report(appliance, 3, 6, 0))
    assert has_element?(view, "#switch-cell-#{lock.id} .control-caption", "Last reported: Unlock")

    view
    |> element("#switch-cell-#{lock.id} button[phx-value-role='activate']", "Lock")
    |> render_click()

    assert_receive {:send_command, %{endpoint: 3, cluster: 6, command: 1}}

    # Pending requests do not keep the appliance icon active after both switches turn off.
    render_after_zigbee_report(view, report(appliance, 1, 6, 0))
    assert has_element?(view, card <> " .cell-active")
    render_after_zigbee_report(view, report(appliance, 2, 6, 0))
    refute has_element?(view, card <> " .cell-active")

    render_after_zigbee_report(view, report(appliance, 3, 6, 1))
    assert has_element?(view, "#switch-cell-#{lock.id}.cell-active")
  end

  test "slider-only appliances render with direct commands", %{conn: conn} do
    {:ok, home} = Homes.create_home(%{name: "Test residence", address: "Test address"})
    {:ok, space} = Homes.create_space(home, %{name: "Kitchen"})
    {:ok, appliance} =
      Homes.create_appliance(space, %{
        name: "Fan",
        mac_address: "AA:BB:CC:DD:EE:FF:00:12",
        protocol: "zigbee"
      })

    {:ok, slider} =
      Homes.create_appliance_cell(appliance, %{type: "slider"}, [
        %{name: "fan speed", role: "value", command_type: "read", endpoint: 1, cluster: 8, attribute: 0, command: []},
        %{name: "fan speed", role: "set_value", command_type: "write", endpoint: 1, cluster: 8, command: [["list"]]}
      ])

    {:ok, temperature} =
      Homes.create_appliance_command(appliance, %{
        name: "temperature", command_type: "read", cluster: 1026, endpoint: 1, attribute: 0,
        command: [["div", 100]]
      })

    {:ok, reset} =
      Homes.create_appliance_command(appliance, %{
        name: "reset", command_type: "write", endpoint: 1, cluster: 5, command: [["static", 9]]
      })

    {:ok, target} =
      Homes.create_appliance_command(appliance, %{
        name: "target", command_type: "write", endpoint: 1, cluster: 5,
        command: [["max", 0], ["min", 100], ["list"]]
      })

    {:ok, lifecycle} =
      Homes.create_appliance_command(appliance, %{
        name: "handshake", command_type: "lifecycle", endpoint: 1, cluster: 5, command: [["static", 0]]
      })

    :ok = Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(appliance.mac_address))
    {:ok, view, _html} = live(conn, ~p"/homes/#{home.slug}/#{space.slug}")

    assert has_element?(view, "#slider-cell-#{slider.id}", "Fan speed")
    refute has_element?(view, ".power-options")
    refute has_element?(view, "#direct-command-#{lifecycle.id}")
    assert_receive {:send_command, %{command_type: "read", cluster: 8}}
    assert_receive {:send_command, %{command_type: "read", cluster: 1026}}

    increase = "#slider-cell-#{slider.id} button[phx-value-direction='up']"
    assert has_element?(view, increase <> "[disabled]")

    render_after_zigbee_report(view, report(appliance, 1, 8, 50))
    render_after_zigbee_report(view, report(appliance, 1, 1026, 2200))
    assert has_element?(view, "#slider-cell-#{slider.id} .volume-heading strong", "50%")
    assert has_element?(view, "#direct-command-#{temperature.id} strong", "22")

    view |> element(increase) |> render_click()
    assert_receive {:send_command, %{cluster: 8, command: [55]}}
    assert has_element?(view, "#slider-cell-#{slider.id} .control-caption", "Requested")

    render_after_zigbee_report(view, report(appliance, 1, 8, 55))
    assert has_element?(view, "#slider-cell-#{slider.id} .volume-heading strong", "55%")
    refute has_element?(view, "#slider-cell-#{slider.id} .control-caption", "Requested")

    # The fixed five-point increment remains clamped to the valid range.
    render_after_zigbee_report(view, report(appliance, 1, 8, 97))
    view |> element(increase) |> render_click()
    assert_receive {:send_command, %{cluster: 8, command: [100]}}

    render_after_zigbee_report(view, report(appliance, 1, 8, 100))
    render_after_zigbee_report(view, report(appliance, 1, 8, 3))
    decrease = "#slider-cell-#{slider.id} button[phx-value-direction='down']"
    view |> element(decrease) |> render_click()
    assert_receive {:send_command, %{cluster: 8, command: [0]}}

    view |> element("#direct-command-#{temperature.id} button") |> render_click()
    assert_receive {:send_command, %{command_type: "read", cluster: 1026}}

    view |> form("#direct-command-#{reset.id} form") |> render_submit()
    assert_receive {:send_command, %{cluster: 5, command: 9}}

    view |> form("#direct-command-#{target.id} form", %{"value" => "invalid"}) |> render_submit()
    assert has_element?(view, "[role='status']", "Could not send Target")
    refute_receive {:send_command, %{cluster: 5}}

    view |> form("#direct-command-#{target.id} form", %{"value" => "42"}) |> render_submit()
    assert_receive {:send_command, %{cluster: 5, command: [42]}}
    assert StewardComponents.space_icon("Living room") == "sofa"
  end

  test "fallback appliance icons render only their supported variants", %{conn: conn} do
    {:ok, home} = Homes.create_home(%{name: "Test residence", address: "Test address"})
    {:ok, space} = Homes.create_space(home, %{name: "Utility Room"})

    appliances =
      for {name, icon} <- [
            {"Dehumidifier", "power"},
            {"Main Water Valve", "switch"},
            {"Vent Damper", "slider"},
            {"Humidity Sensor", "appliance"}
          ] do
        {:ok, appliance} =
          Homes.create_appliance(space, %{
            name: name,
            mac_address: "fallback-#{icon}",
            protocol: "zigbee"
          })

        case icon do
          "power" ->
            switch_cell(appliance, 1, "on", "off", "power")

          "switch" ->
            switch_cell(appliance, 1, "open", "close", "position")

          "slider" ->
            {:ok, _} = Homes.create_appliance_cell(appliance, %{type: "slider"}, [
              %{name: "position", role: "value", command_type: "read", endpoint: 1, cluster: 8, attribute: 0, command: []},
              %{name: "position", role: "set_value", command_type: "write", endpoint: 1, cluster: 8, command: [["max", 0], ["min", 100], ["list"]]}
            ])

          "appliance" ->
            {:ok, _} = Homes.create_appliance_command(appliance, %{
              name: "humidity", command_type: "read", endpoint: 1, cluster: 0x0405, attribute: 0,
              command: [["div", 100]]
            })
        end

        {appliance, icon}
      end

    {:ok, view, _} = live(conn, ~p"/homes/#{home.slug}/#{space.slug}")

    for {appliance, icon} <- appliances do
      card = "#appliance-#{appliance.slug}"
      assert has_element?(view, card <> " .device-icon use[href='/images/argus-icons.svg##{icon}']")

      if icon in ["power", "switch"] do
        assert has_element?(view, card <> " .device-icon-active use[href='/images/argus-icons.svg##{icon}-active']")
        refute has_element?(view, card <> " .cell-active")
        render_after_zigbee_report(view, report(appliance, 1, 6, 1))
        assert has_element?(view, card <> " .cell-active")
      else
        refute has_element?(view, card <> " .device-icon-active")
        refute has_element?(view, card <> " .device-icon-idle")
      end
    end
  end

  defp switch_cell(appliance, endpoint, activate, deactivate, state) do
    {:ok, cell} =
      Homes.create_appliance_cell(appliance, %{type: "switch"}, [
        %{name: activate, role: "activate", command_type: "write", endpoint: endpoint, cluster: 6, command: [["static", 1]]},
        %{name: deactivate, role: "deactivate", command_type: "write", endpoint: endpoint, cluster: 6, command: [["static", 0]]},
        %{name: state, role: "activation_state", command_type: "read", endpoint: endpoint, cluster: 6,
          attribute: 0, command: [["lookup", [[0, deactivate], [1, activate]]]]}
      ])

    cell
  end

  defp report(appliance, endpoint, cluster, value) do
    %{
      "mac_address" => String.downcase(appliance.mac_address),
      "endpoint" => endpoint,
      "cluster" => cluster,
      "data" => %{"attribute" => 0, "value" => value}
    }
  end

  defp render_after_zigbee_report(view, report) do
    ZigbeeWorker.handle_daemon_info(%{"state_update" => report}, %{})
    # SpaceLive queues a separate component update when it receives a report.
    :sys.get_state(view.pid)
    render(view)
  end
end
