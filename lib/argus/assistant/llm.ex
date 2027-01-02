defmodule Argus.Assistant.LLM do
  alias Argus.Assistant.Tools
  alias Argus.Settings

  def prompt_argus_llm(messages, settings \\ Settings.get()) do
    messages
    |> call_ollama(settings)
    |> handle_ollama_response()
  end

  def preload_model, do: call_ollama([], Settings.get())

  def list_models do
    port = Application.fetch_env!(:argus, :ollama_port)

    with {:ok, %HTTPoison.Response{status_code: 200, body: body}} <-
           HTTPoison.get("http://localhost:#{port}/api/tags", [],
             timeout: 2_000,
             recv_timeout: 2_000
           ),
         {:ok, %{"models" => models}} when is_list(models) <- Jason.decode(body) do
      names = for %{"name" => name} <- models, is_binary(name) and name != "", do: name
      {:ok, names |> Enum.uniq() |> Enum.sort()}
    else
      _ -> {:error, :models_unavailable}
    end
  end

  def request_payload(messages, settings) do
    %{
      "model" => settings.ollama_model,
      "messages" => messages,
      "tools" => Tools.definitions(),
      "think" => settings.thinking,
      "stream" => false,
      "keep_alive" => -1,
      "options" => %{
        "num_ctx" => settings.ollama_context_window
      }
    }
  end

  defp call_ollama(messages, settings) do
    payload = request_payload(messages, settings)
    port = Application.fetch_env!(:argus, :ollama_port)

    opts = [
      timeout: settings.ollama_connect_timeout_ms,
      recv_timeout: settings.ollama_response_timeout_ms
    ]

    case HTTPoison.post(
          "http://localhost:#{port}/api/chat",
          Jason.encode!(payload),
          [{"Content-Type", "application/json"}],
          opts
        ) do
      {:ok, %HTTPoison.Response{status_code: 200, body: body}} ->
        decode_ollama_response(body)

      {:ok, %HTTPoison.Response{status_code: status, body: body}} ->
        {:error, {:http_error, status, body}}

      {:error, reason} ->
        {:error, {:request_failed, reason}}
    end
  end

  defp handle_ollama_response({:ok, decoded}) do
    message = decoded["message"]

    tool_calls =
      (message["tool_calls"] || [])
      |> Tools.execute_tool_calls()

    {:ok, Map.put(message, "tool_calls", tool_calls)}
  end

  defp handle_ollama_response({:error, reason}) do
    {:error, format_llm_error(reason)}
  end

  defp decode_ollama_response(body) do
    case Jason.decode(body) do
      {:ok, decoded} ->
        {:ok, decoded}

      {:error, reason} ->
        {:error, {:invalid_json, reason, body}}
    end
  end

  defp format_llm_error({:http_error, status, body}),
    do: "Ollama returned HTTP #{status}: #{body}"

  defp format_llm_error({:request_failed, reason}),
    do: "Ollama request failed: #{inspect(reason)}"

  defp format_llm_error({:invalid_json, reason, _body}),
    do: "Ollama returned invalid JSON: #{inspect(reason)}"
end
