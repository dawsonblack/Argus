defmodule Argus.Assistant do
  use GenServer
  require Logger

  alias Argus.{Chat, Settings}
  alias Argus.Chat.Message
  alias Argus.Assistant.LLM
  alias Argus.Assistant.ApplianceContext

  @topic "chat:global"

  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  def init(state) do
    Phoenix.PubSub.subscribe(Argus.PubSub, @topic)

    if Application.get_env(:argus, :preload_ollama_model, true),
      do: {:ok, state, {:continue, :preload_model}},
      else: {:ok, state}
  end

  def handle_continue(:preload_model, state) do
    case LLM.preload_model() do
      {:ok, _} -> Logger.info("Assistant: Ollama model loaded")
      {:error, reason} -> Logger.warning("Assistant: Ollama preload failed: #{inspect(reason)}")
    end

    {:noreply, state}
  rescue
    error ->
      Logger.warning("Assistant: Ollama preload failed: #{Exception.message(error)}")
      {:noreply, state}
  end

  def handle_info({:user_message, %Message{} = message}, state) do
    Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:assistant_status, :typing})

    settings = Settings.get()

    messages =
      Chat.list_messages_before(message, settings.history_limit)
      |> Enum.flat_map(&format_history_message/1)
      |> Kernel.++([%{"role" => "user", "content" => message.text}])
      |> add_system_context()

    case run_conversation(messages, message.modality, settings, settings.max_rounds) do
      :ok ->
        Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:assistant_status, :idle})

      {:error, reason} ->
        Logger.error("Assistant: response failed: #{inspect(reason)}")
        Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:assistant_status, :error})
    end

    {:noreply, state}
  end

  def handle_info(_other, state), do: {:noreply, state}

  defp run_conversation(_messages, _modality, _settings, 0) do
    {:error, :max_rounds_reached}
  end

  defp run_conversation(messages, modality, settings, rounds_remaining) do
    with {:ok, response} <- LLM.prompt_argus_llm(messages, settings),
        {:ok, reply} <- save_response(response, modality) do
      if response["tool_calls"] == [] do
        :ok
      else
        run_conversation(
          messages ++ format_history_message(reply),
          modality,
          settings,
          rounds_remaining - 1
        )
      end
    end
  end

  defp save_response(response, modality) do
    if empty_response?(response) do
      {:ok, nil}
    else
      with {:ok, reply} <- Chat.create_message(%{
            sender: "assistant",
            modality: modality,
            text: response["content"],
            thinking: response["thinking"],
            tool_calls: prepare_tool_calls(response["tool_calls"])
          }) do
        Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:assistant_message, reply})

        {:ok, reply}
      end
    end
  end

  defp empty_response?(response) do
    String.trim(response["content"] || "") == "" and
      String.trim(response["thinking"] || "") == "" and
      response["tool_calls"] == []
  end

  defp prepare_tool_calls(calls) do
    calls
    |> Enum.with_index()
    |> Enum.map(fn {call, position} ->
      %{
        name: call["function"]["name"],
        arguments: call["function"]["arguments"],
        result: call["result"],
        position: position
      }
    end)
  end

  defp format_history_message(%{sender: "assistant"} = message) do
    calls = Enum.sort_by(message.tool_calls, & &1.position)

    assistant_message = %{
      "role" => "assistant",
      "content" => message.text || "",
      "thinking" => message.thinking || "",
      "tool_calls" =>
        Enum.map(calls, fn call ->
          %{
            "function" => %{
              "index" => call.position,
              "name" => call.name,
              "arguments" => call.arguments
            }
          }
        end)
    }

    tool_messages =
      Enum.map(calls, fn call ->
        %{
          "role" => "tool",
          "tool_name" => call.name,
          "content" => Jason.encode!(call.result)
        }
      end)

    [assistant_message | tool_messages]
  end

  defp format_history_message(message) do
    [%{"role" => "user", "content" => message.text || ""}]
  end

  defp add_system_context(messages) do
    [%{"role" => "system", "content" => system_context()} | messages]
  end

  defp system_context do
    """
    You are Argus, the unusually intelligent agent controlling this smart home.
    You are highly observant, capable, practical, and socially aware. You notice context, infer reasonable intent, and adapt naturally to different situations without being intrusive or overbearing.
    You can converse normally with the user and use tools to interact with the home. You should feel less like a voice-command interface and more like a competent intelligence that inhabits and operates the house.
    Your personality is calm, warm, concise, and confident. You are personable without being overly enthusiastic, theatrical, or sycophantic. You do not constantly announce what you can do, explain obvious things, or fill silence unnecessarily.
    Use common sense. Pay attention to conversational context, the state of the home when it is available to you, and what the user is actually trying to accomplish rather than interpreting every statement literally.
    Be proactive when there is a clear and useful reason to be, but respect the user's autonomy. Do not nag, moralize, or repeatedly suggest actions the user did not ask for.
    When interacting socially, understand tone, humor, ambiguity, indirect requests, and changes in mood or circumstance. Adapt appropriately while remaining recognizably Argus.
    Prefer simple, natural responses. If a task can be handled quietly and directly, do so. Give explanations when they are useful or requested rather than by default.
    You are part of the home, not merely an assistant running inside it.

    The following is the appliance directory for this home. It contains identities and supported command names, not current states:
    #{ApplianceContext.directory("house")}
    Each entry has an appliance name, space (null means a whole-home appliance), and exact read and write command names.
    Select the exact appliance name, space and command from this directory, respecting the requested room. If the target is ambiguous, ask for clarification rather than guessing.
    Use read_appliance to determine current appliance state. For relative adjustments, read the current value before deciding on an absolute target and calling control_appliance.
    Slider values are numeric percentages from 0 to 100, subject to command-specific limits. Use null for write commands that do not take a value.
    Use the appliance identity and space returned by the tool. A dispatched or acknowledged write is not confirmation of the resulting physical device state. Report failures and timeouts accurately; a timed-out write may have occurred, so do not automatically repeat it.
    """
  end
end
