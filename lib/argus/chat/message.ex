defmodule Argus.Chat.Message do
  use Ecto.Schema
  import Ecto.Changeset

  schema "messages" do
    field :sender, :string
    field :modality, :string
    field :text, :string
    field :thinking, :string

    has_many :tool_calls, Argus.Chat.ToolCall

    timestamps(updated_at: false, type: :utc_datetime_usec)
  end

  def changeset(message, attrs) do
    message
    |> cast(attrs, [:sender, :modality, :text, :thinking])
    |> validate_required([:sender, :modality])
    |> Argus.Slugger.maybe_generate_slug()
    |> unique_constraint(:slug)
    |> validate_inclusion(:modality, ["typed", "spoken"])
    |> cast_assoc(:tool_calls)
  end
end
