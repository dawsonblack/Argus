defmodule Argus.Assistant do
  use GenServer

  alias Argus.Chat
  alias Argus.Assistant.CommandParsing

  @topic "chat:global"

  def start_link(_), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  def init(state) do
    Phoenix.PubSub.subscribe(Argus.PubSub, @topic)
    {:ok, state}
  end

  def handle_info({:user_message, message}, state) do
    Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:assistant_status, :typing})

    response = CommandParsing.parse_message(message[:text])
    IO.puts("PARSED MESSAGE RECEIVED:")
    IO.inspect(response)

    reply =
    case response do
      {_, nil} ->
       "Something went wrong" #TODO: this has to do with json validation, have a better message for this

      {_, reply} -> reply
    end

    if reply == :tool_only do
      Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:assistant_status, :idle})
    else
      case Chat.create_message(%{sender: "assistant", modality: message[:modality], text: reply}) do
        {:ok, reply} ->
          Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:assistant_message, reply})
        _other ->
          Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:assistant_status, :error})
      end
    end

    {:noreply, state}
  end

  def handle_info(_other, state), do: {:noreply, state}
end
