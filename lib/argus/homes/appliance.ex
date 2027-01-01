defmodule Argus.Homes.Appliance do
  use Ecto.Schema
  import Ecto.Changeset

  schema "appliances" do
    field :name, :string
    field :mac_address, :string
    field :protocol, :string
    field :slug, :string
    field :type, Ecto.Enum, values: [:switch, :switch_slider], default: :switch

    belongs_to :home, Argus.Homes.Home
    belongs_to :space, Argus.Homes.Space

    has_many :appliance_commands, Argus.Homes.ApplianceCommand
    has_many :appliance_cells, Argus.Homes.ApplianceCell

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(appliance, attrs) do
    appliance
    |> cast(attrs, [:name, :mac_address, :protocol, :type])
    |> validate_required([:name, :mac_address, :protocol, :type])
    |> Argus.Slugger.maybe_generate_slug()
    |> unique_constraint(:slug, name: :unique_appliance_home_slug)
    |> unique_constraint(:slug, name: :unique_appliance_space_slug)
  end
end
