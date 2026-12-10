defmodule Argus.Assistant do
  use GenServer

  alias Argus.Chat
  alias Argus.Assistant.LLM

  @topic "chat:global"

  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  def init(state) do
    Phoenix.PubSub.subscribe(Argus.PubSub, @topic)
    {:ok, state}
  end

  def handle_info({:user_message, message}, state) do
    Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:assistant_status, :typing})

    history =
      Chat.list_recent_messages(4)
      |> Enum.drop(-1)
      |> Enum.map(fn msg ->
        %{
          "role" => if(msg.sender == "assistant", do: "assistant", else: "user"),
          "content" => msg.text || ""
        }
      end)


    with {:ok, response} <- LLM.prompt_argus_llm(message[:text], history),
         {:ok, reply} <- Chat.create_message(%{
           sender: "assistant",
           modality: message[:modality],
           text: response["content"],
           thinking: response["thinking"],
           tool_calls: prepare_tool_calls(response["tool_calls"])
         }) do
      Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:assistant_message, reply})

    else
      {:error, reason} ->
        IO.inspect(reason, label: "ASSISTANT ERROR")
        Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:assistant_status, :error})
    end

    {:noreply, state}
  end

  def handle_info(_other, state), do: {:noreply, state}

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
end
