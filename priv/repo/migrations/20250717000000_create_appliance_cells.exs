defmodule Argus.Repo.Migrations.CreateApplianceCells do
  use Ecto.Migration

  def change do
    create table(:appliance_cells) do
    add :appliance_id, references(:appliances, on_delete: :delete_all), null: false
    add :type, :string, null: false

    timestamps(type: :utc_datetime)
  end

  create index(:appliance_cells, [:appliance_id])
  create unique_index(:appliance_cells, [:id, :appliance_id])

  create constraint(:appliance_cells, :appliance_cell_type_valid,
    check: "type IN ('switch', 'slider')"
  )
  end
end
