defmodule Argus.Settings do
  @moduledoc "Persistent, residence-wide runtime preferences."

  use Ecto.Schema
  import Ecto.Changeset
  alias Argus.Repo

  @settings_id 1
  @ranges [
    max_rounds: 1..100,
    history_limit: 0..500,
    slider_increment: 1..100,
    ollama_port: 1..65_535,
    ollama_context_window: 512..1_048_576,
    ollama_connect_timeout_ms: 100..120_000,
    ollama_response_timeout_ms: 1_000..1_800_000,
    device_timeout_ms: 100..60_000
  ]
  @fields Keyword.keys(@ranges) ++ [:thinking, :ollama_model]

  schema "settings" do
    field :max_rounds, :integer, default: 10
    field :history_limit, :integer, default: 5
    field :thinking, :boolean, default: false
    field :slider_increment, :integer, default: 5
    field :ollama_model, :string
    field :ollama_port, :integer
    field :ollama_context_window, :integer
    field :ollama_connect_timeout_ms, :integer, default: 30_000
    field :ollama_response_timeout_ms, :integer, default: 180_000
    field :device_timeout_ms, :integer, default: 5_000
  end

  def defaults do
    %__MODULE__{
      id: @settings_id,
      ollama_model: Application.fetch_env!(:argus, :ollama_model),
      ollama_port: Application.fetch_env!(:argus, :ollama_port),
      ollama_context_window: Application.fetch_env!(:argus, :ollama_context_window)
    }
  end

  def get, do: Repo.get(__MODULE__, @settings_id) || defaults()

  def range(field), do: Keyword.fetch!(@ranges, field)

  def changeset(settings, attrs \\ %{}) do
    changeset =
      settings
      |> cast(attrs, @fields, empty_values: [])
      |> update_change(:ollama_model, fn model -> String.trim(model || "") end)
      |> validate_required(@fields)
      |> validate_length(:ollama_model, max: 255)

    Enum.reduce(@ranges, changeset, fn {field, range}, acc ->
      validate_number(acc, field,
        greater_than_or_equal_to: range.first,
        less_than_or_equal_to: range.last
      )
    end)
  end

  def update(attrs) do
    settings = get()
    changeset = changeset(settings, attrs)

    case settings.__meta__.state do
      :built ->
        Repo.insert(changeset,
          on_conflict: {:replace, @fields},
          conflict_target: :id,
          returning: true
        )

      :loaded ->
        Repo.update(changeset)
    end
  end
end
