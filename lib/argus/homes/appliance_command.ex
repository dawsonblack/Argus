defmodule Argus.Homes.ApplianceCommand do
  use Ecto.Schema
  import Ecto.Changeset

  alias Argus.Homes.CellTypes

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
    belongs_to :appliance_cell, Argus.Homes.ApplianceCell

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(appliance_command, attrs) do
    changeset = command_changeset(appliance_command, attrs)

    if is_nil(get_field(changeset, :role)) do
      changeset
    else
      add_error(changeset, :role, "must be absent for a direct appliance command")
    end
  end

  @doc false
  def cell_changeset(appliance_command, attrs, cell_type) do
    appliance_command
    |> command_changeset(attrs)
    |> validate_required([:role])
    |> validate_cell_role(cell_type)
  end

  defp command_changeset(appliance_command, attrs) do
    appliance_command
    |> cast(attrs, [:name, :command_type, :role, :command, :uuid, :cluster, :endpoint, :attribute])
    |> validate_required([:name, :command_type, :command])
    |> validate_inclusion(:command_type, ["read", "write", "lifecycle"])
    |> foreign_key_constraint(:appliance_id)
    |> foreign_key_constraint(:appliance_cell_id, name: :appliance_commands_cell_owner_fkey)
    |> unique_constraint(:role, name: :appliance_commands_cell_role_index)
    |> check_constraint(:role, name: :appliance_commands_role_attachment_valid)
    |> check_constraint(:role, name: :appliance_commands_cell_contract_valid)
    |> check_constraint(:command_type, name: :command_type_valid)
  end

  defp validate_cell_role(changeset, cell_type) do
    role = get_field(changeset, :role)

    case CellTypes.command_type(cell_type, role) do
      {:ok, required_type} ->
        if get_field(changeset, :command_type) == required_type do
          changeset
        else
          add_error(changeset, :command_type, "must be #{required_type} for this cell role")
        end

      :error when is_nil(role) ->
        changeset

      :error ->
        add_error(changeset, :role, "is not supported by this cell type")
    end
  end
end
