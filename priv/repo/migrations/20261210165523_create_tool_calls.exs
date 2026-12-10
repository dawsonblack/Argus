defmodule Argus.Repo.Migrations.CreateToolCalls do
  use Ecto.Migration

  def change do
    create table(:tool_calls) do
      add :message_id, references(:messages, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :arguments, :map, null: false
      add :result, :map
      add :position, :integer, null: false

      timestamps(updated_at: false, type: :utc_datetime_usec)
    end

    create unique_index(:tool_calls, [:message_id, :position])
  end
end
