defmodule ArgusWeb.SettingsLiveTest do
  use ArgusWeb.ConnCase
  import Phoenix.LiveViewTest
  alias Argus.Settings

  test "settings are reachable, editable and persisted across visits", %{conn: conn} do
    {:ok, homes, _} = live(conn, ~p"/homes")
    assert has_element?(homes, "a[href='/settings']")

    {:ok, view, _} = live(conn, ~p"/settings")

    assert has_element?(view, "a[href='/settings'][aria-current='page']")
    assert has_element?(view, "#settings_max_rounds[value='10']")
    assert has_element?(view, "#settings_thinking option[value='false'][selected]")
    refute has_element?(view, "#settings_ollama_port")
    refute has_element?(view, "#settings_slider_increment")
    assert has_element?(view, ".settings-panel--advanced #advanced-settings-warning")
    assert has_element?(view, ".settings-panel--advanced #settings_ollama_model")
    assert has_element?(view, ".settings-panel--advanced #settings_ollama_context_window")
    assert has_element?(view, ".settings-panel--advanced #settings_device_timeout_ms")

    assert view
           |> form("#argus-settings", settings: %{
             max_rounds: "4",
             history_limit: "0",
             thinking: "true",
             ollama_context_window: "4096"
           })
           |> render_submit() =~ "Settings saved."

    assert Settings.get().max_rounds == 4
    assert Settings.get().history_limit == 0
    assert Settings.get().thinking
    assert Settings.get().ollama_context_window == 4096

    {:ok, refreshed, _} = live(conn, ~p"/settings")
    assert has_element?(refreshed, "#settings_max_rounds[value='4']")
    assert has_element?(refreshed, "#settings_thinking option[value='true'][selected]")
  end

  test "invalid input shows feedback without changing saved preferences", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/settings")

    assert view
           |> form("#argus-settings", settings: %{ollama_context_window: "0"})
           |> render_submit() =~ "Check the highlighted settings."

    assert has_element?(view, "#settings_ollama_context_window[aria-invalid='true']")
    assert Settings.get().ollama_context_window == Application.fetch_env!(:argus, :ollama_context_window)
  end
end
