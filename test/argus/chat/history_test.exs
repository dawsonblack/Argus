defmodule Argus.Chat.HistoryTest do
  use Argus.DataCase, async: true
  alias Argus.Chat

  test "history contains at most the requested prior messages, not the current or queued messages" do
    {:ok, first} = Chat.create_message(%{sender: "Dawson", modality: "typed", text: "First"})

    {:ok, reply} =
      Chat.create_message(%{sender: "assistant", modality: "typed", text: "Reply", tool_calls: [
        %{name: "evaluate_math", arguments: %{"latex" => "1+1"}, result: %{"value" => 2}, position: 0}
      ]})

    {:ok, current} = Chat.create_message(%{sender: "Dawson", modality: "typed", text: "Current"})
    {:ok, _queued} = Chat.create_message(%{sender: "Dawson", modality: "typed", text: "Queued"})

    assert Chat.list_messages_before(current, 0) == []
    assert [recent] = Chat.list_messages_before(current, 1)
    assert recent.id == reply.id
    assert [%{name: "evaluate_math"}] = recent.tool_calls
    assert Enum.map(Chat.list_messages_before(current, 5), & &1.id) == [first.id, reply.id]
  end
end
