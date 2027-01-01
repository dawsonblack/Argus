defmodule Argus.Repo.Migrations.CreateApplianceCommands do
  use Ecto.Migration

  def change do
    create table(:appliance_commands) do
      add :name, :string, null: false
      add :command_type, :string, null: false
      add :role, :string
      add :command, :string, null: false
      add :uuid, :string
      add :cluster, :integer
      add :endpoint, :integer
      add :attribute, :integer

      add :appliance_id, references(:appliances), null: false

      add :appliance_cell_id,
          references(:appliance_cells,
            with: [appliance_id: :appliance_id],
            name: :appliance_commands_cell_owner_fkey,
            on_delete: :delete_all
          )

      timestamps(type: :utc_datetime)
    end

    create index(:appliance_commands, [:appliance_id])

    create unique_index(:appliance_commands, [:appliance_cell_id, :role],
      name: :appliance_commands_cell_role_index
    )

    create constraint(:appliance_commands, :command_type_valid,
      check: "command_type IN ('read', 'write', 'lifecycle')"
    )

    create constraint(:appliance_commands, :appliance_commands_role_attachment_valid,
      check: """
      (appliance_cell_id IS NULL AND role IS NULL)
      OR (appliance_cell_id IS NOT NULL AND role IS NOT NULL)
      """
    )

    create constraint(:appliance_commands, :appliance_command_role_valid,
      check: """
      role IS NULL
      OR (role IN ('activate', 'deactivate', 'set_value') AND command_type = 'write')
      OR (role IN ('activation_state', 'value') AND command_type = 'read')
      """
    )
  end
end
