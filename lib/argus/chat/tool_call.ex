defmodule Argus.Chat.ToolCall do
  use Ecto.Schema
  import Ecto.Changeset

  schema "tool_calls" do
    field :name, :string
    field :arguments, :map
    field :result, :map
    field :position, :integer

    belongs_to :message, Argus.Chat.Message

    timestamps(updated_at: false, type: :utc_datetime_usec)
  end

  def changeset(tool_call, attrs) do
    tool_call
    |> cast(attrs, [:name, :arguments, :result, :position])
    |> validate_required([:name, :arguments, :position])
  end
end
