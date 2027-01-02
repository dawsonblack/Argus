defmodule Argus.Repo.Migrations.CreateSettings do
  use Ecto.Migration

  def change do
    create table(:settings) do
      add :max_rounds, :integer, null: false
      add :history_limit, :integer, null: false
      add :thinking, :boolean, null: false
      add :slider_increment, :integer, null: false
      add :ollama_model, :string, null: false
      add :ollama_port, :integer, null: false
      add :ollama_context_window, :integer, null: false
      add :ollama_connect_timeout_ms, :integer, null: false
      add :ollama_response_timeout_ms, :integer, null: false
      add :device_timeout_ms, :integer, null: false
    end

    create constraint(:settings, :single_settings_row, check: "id = 1")
  end
end
