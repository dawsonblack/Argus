defmodule Argus.Homes.ApplianceCell do
  use Ecto.Schema
  import Ecto.Changeset

  alias Argus.Homes.{Appliance, ApplianceCommand, CellTypes}

  schema "appliance_cells" do
    field :type, :string

    belongs_to :appliance, Appliance
    has_many :appliance_commands, ApplianceCommand

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(cell, attrs, command_attrs) do
    changeset =
      cell
      |> cast(attrs, [:type])
      |> validate_required([:appliance_id, :type])
      |> validate_inclusion(:type, CellTypes.types())
      |> foreign_key_constraint(:appliance_id)
      |> check_constraint(:type, name: :appliance_cell_type_valid)

    type = get_field(changeset, :type)

    case CellTypes.definition(type) do
      {:ok, roles} ->
        commands =
          Enum.map(command_attrs, fn attrs ->
            %ApplianceCommand{}
            |> change(appliance_id: cell.appliance_id)
            |> ApplianceCommand.cell_changeset(attrs, type)
          end)

        changeset
        |> put_assoc(:appliance_commands, commands)
        |> validate_complete(roles, commands)

      :error ->
        changeset
    end
  end

  defp validate_complete(changeset, roles, commands) do
    actual_roles = Enum.map(commands, &get_field(&1, :role))

    if Enum.sort(actual_roles) == Enum.sort(Map.keys(roles)) do
      changeset
    else
      add_error(changeset, :appliance_commands, "must contain exactly one command per required role")
    end
  end
end
