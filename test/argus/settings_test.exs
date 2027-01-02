defmodule Argus.SettingsTest do
  use Argus.DataCase, async: true
  alias Argus.Settings
  alias Argus.Assistant.LLM

  test "defaults preserve existing runtime configuration before the first save" do
    settings = Settings.get()
    assert settings.max_rounds == 10
    assert settings.history_limit == 5
    assert settings.thinking == false
    assert settings.ollama_model == Application.fetch_env!(:argus, :ollama_model)
    assert settings.ollama_context_window == Application.fetch_env!(:argus, :ollama_context_window)
    assert settings.ollama_connect_timeout_ms == 30_000
    assert settings.ollama_response_timeout_ms == 180_000
    assert settings.device_timeout_ms == 5_000
  end

  test "settings survive subsequent reads and partial updates" do
    assert {:ok, _} =
             Settings.update(%{
               max_rounds: 3,
               history_limit: 0,
               thinking: true,
               ollama_model: "qwen3:4b",
               ollama_context_window: 4096,
               ollama_connect_timeout_ms: 2000,
               ollama_response_timeout_ms: 90_000,
               device_timeout_ms: 8000
             })

    settings = Settings.get()
    assert settings.max_rounds == 3
    assert settings.history_limit == 0
    assert settings.thinking == true
    assert settings.ollama_connect_timeout_ms == 2000
    assert settings.ollama_response_timeout_ms == 90_000
    assert settings.device_timeout_ms == 8000

    messages = [%{"role" => "user", "content" => "Hello"}]
    payload = LLM.request_payload(messages, settings)
    assert payload["messages"] == messages
    assert payload["think"] == true
    assert payload["model"] == "qwen3:4b"
    assert payload["options"]["num_ctx"] == 4096

    assert {:ok, _} = Settings.update(%{thinking: false})
    assert LLM.request_payload(messages, Settings.get())["think"] == false
    assert Settings.get().ollama_response_timeout_ms == 90_000
    assert Repo.aggregate(Settings, :count) == 1
  end

  test "invalid settings are not persisted" do
    original = Settings.get()

    for {field, value} <- [
          {:max_rounds, 0},
          {:history_limit, -1},
          {:history_limit, ""},
          {:thinking, "maybe"},
          {:ollama_model, " "},
          {:ollama_context_window, 0},
          {:ollama_connect_timeout_ms, -1},
          {:ollama_response_timeout_ms, 0},
          {:device_timeout_ms, 0}
        ] do
      assert {:error, changeset} = Settings.update(%{field => value})
      assert Map.has_key?(errors_on(changeset), field)
    end

    assert Settings.get() == original
  end
end
