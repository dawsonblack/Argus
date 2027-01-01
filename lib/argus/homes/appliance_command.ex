defmodule Argus.Homes.ApplianceCommand do
  use Ecto.Schema
  import Ecto.Changeset

  schema "appliance_commands" do
    field :name, :string
    field :command_type, :string
    field :role, :string
    field :command, :string
    field :uuid, :string
    field :cluster, :integer
    field :endpoint, :integer
    field :attribute, :integer

    belongs_to :appliance, Argus.Homes.Appliance

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(appliance_command, attrs) do
    appliance_command
    |> cast(attrs, [:name, :command_type, :role, :command, :uuid, :cluster, :endpoint, :attribute])
    |> validate_required([:name, :command_type, :command])
  end
end
