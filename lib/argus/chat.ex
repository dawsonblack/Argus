defmodule Argus.Chat do
  import Ecto.Query, warn: false
  alias Argus.Chat.Message
  alias Argus.Repo

  def list_messages do
    Message
    |> order_by([m], [asc: m.inserted_at, asc: m.id])
    |> preload(:tool_calls)
    |> Repo.all()
  end

  def list_messages_before(%Message{} = message, limit) do
    Message
    |> where(
      [m],
      m.inserted_at < ^message.inserted_at or
        (m.inserted_at == ^message.inserted_at and m.id < ^message.id)
    )
    |> order_by([m], [desc: m.inserted_at, desc: m.id])
    |> limit(^limit)
    |> preload(:tool_calls)
    |> Repo.all()
    |> Enum.reverse()
  end

  def get_message!(id), do: Repo.get!(Message, id)

  def create_message(attrs \\ %{}) do
    %Message{}
    |> Message.changeset(attrs)
    |> Repo.insert()
  end

  def update_message(%Message{} = message, attrs) do
    message
    |> Message.changeset(attrs)
    |> Repo.update()
  end

  def delete_message(%Message{} = message) do
    Repo.delete(message)
  end

  def message_changeset(%Message{} = message, attrs \\ %{}) do
    Message.changeset(message, attrs)
  end
end
