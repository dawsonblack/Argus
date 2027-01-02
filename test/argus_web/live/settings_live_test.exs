defmodule ArgusWeb.SettingsLiveTest do
  use ArgusWeb.ConnCase
  import Phoenix.LiveViewTest
  alias Argus.Settings

  @alternate_model "cabalbl4/qwen4-35b-a3b:ud_3_5_q4_K_XL"

  defmodule OllamaStub do
    import Plug.Conn

    def init(opts), do: Keyword.fetch!(opts, :response)

    def call(%Plug.Conn{method: "GET", request_path: "/api/tags"} = conn, {status, body}) do
      conn
      |> put_resp_content_type("application/json")
      |> send_resp(status, body)
    end

    def call(conn, _response), do: send_resp(conn, 404, "")
  end

  setup tags do
    original_port = Application.fetch_env!(:argus, :ollama_port)
    current_model = Application.fetch_env!(:argus, :ollama_model)

    response =
      Map.get(
        tags,
        :ollama_response,
        {200, Jason.encode!(%{models: [%{name: current_model}, %{name: @alternate_model}]})}
      )

    server =
      start_supervised!(
        {Bandit,
         plug: {OllamaStub, response: response},
         ip: {127, 0, 0, 1},
         port: 0,
         startup_log: false}
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(server)
    Application.put_env(:argus, :ollama_port, port)
    on_exit(fn -> Application.put_env(:argus, :ollama_port, original_port) end)
    :ok
  end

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
    assert has_element?(view, ".settings-panel--advanced select#settings_ollama_model")
    assert has_element?(view, "#settings_ollama_model option[value='#{@alternate_model}']")
    assert has_element?(view, "#settings_ollama_model option[selected]", Settings.get().ollama_model)
    assert has_element?(view, ".settings-panel--advanced #settings_ollama_context_window")
    assert has_element?(view, ".settings-panel--advanced #settings_device_timeout_ms")

    assert view
           |> form("#argus-settings", settings: %{
             max_rounds: "4",
             history_limit: "0",
             thinking: "true",
             ollama_model: @alternate_model,
             ollama_context_window: "4096"
           })
           |> render_submit() =~ "Settings saved."

    assert Settings.get().max_rounds == 4
    assert Settings.get().history_limit == 0
    assert Settings.get().thinking
    assert Settings.get().ollama_model == @alternate_model
    assert Settings.get().ollama_context_window == 4096

    {:ok, refreshed, _} = live(conn, ~p"/settings")
    assert has_element?(refreshed, "#settings_max_rounds[value='4']")
    assert has_element?(refreshed, "#settings_thinking option[value='true'][selected]")
    assert has_element?(
             refreshed,
             "#settings_ollama_model option[value='#{@alternate_model}'][selected]"
           )
  end

  @tag ollama_response: {503, ""}
  test "a failed model lookup retains the saved model and allows other changes", %{conn: conn} do
    original_model = Settings.get().ollama_model
    {:ok, view, _} = live(conn, ~p"/settings")

    assert has_element?(view, "#settings_ollama_model option[selected]", original_model)
    assert has_element?(view, "#model-help", "Could not load Ollama models")

    assert view
           |> form("#argus-settings", settings: %{max_rounds: "4"})
           |> render_submit() =~ "Settings saved."

    assert Settings.get().ollama_model == original_model
    assert Settings.get().max_rounds == 4
  end

  test "a missing saved model remains selected until another model is chosen", %{conn: conn} do
    assert {:ok, _} = Settings.update(%{ollama_model: "removed:model"})
    {:ok, view, _} = live(conn, ~p"/settings")

    assert has_element?(view, "#settings_ollama_model option[value='removed:model'][selected]")
    assert has_element?(view, "#settings_ollama_model option[value='#{@alternate_model}']")
    assert has_element?(view, "#model-help", "Your current model is not installed")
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
