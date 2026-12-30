defmodule Argus.Assistant.LLM do
  alias Argus.Assistant.Tools

  def prompt_argus_llm(messages) do
    messages
    |> call_ollama()
    |> handle_ollama_response()
  end

  defp call_ollama(messages) do
    port = Application.get_env(:argus, :ollama_port)

    payload = %{
      "model" => Application.get_env(:argus, :ollama_model),
      "messages" => messages,
      "tools" => Tools.definitions(),
      "think" => false,
      "stream" => false,
      "options" => %{
        "num_ctx" => Application.get_env(:argus, :ollama_context_window)
      }
    }

    opts = [
      timeout: 30_000, #max time to connect to ollama
      recv_timeout: 180_000 #max time to wait for a response from ollama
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
    IO.inspect(decoded, label: "OLLAMA RESPONSE", pretty: true)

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
