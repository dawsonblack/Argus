defmodule Argus.Assistant.ApplianceContext do
  alias Argus.Homes
  alias Argus.Repo

  def directory(home_slug) do
    case Homes.get_home_by_slug(home_slug) do
      nil ->
        "[]"

      home ->
        home
        |> Homes.list_appliances_in_home()
        |> Repo.preload([:space, :appliance_commands])
        |> Enum.sort_by(& &1.id)
        |> Enum.map(fn appliance ->
          %{
            id: appliance.id,
            name: appliance.name,
            space: appliance.space && appliance.space.name,
            read: command_names(appliance, "read"),
            write: command_names(appliance, "write")
          }
        end)
        |> Ymlr.document!()
    end
  end

  defp command_names(appliance, type) do
    appliance.appliance_commands
    |> Enum.filter(&(&1.command_type == type))
    |> Enum.map(& &1.name)
    |> Enum.uniq()
    |> Enum.sort()
  end
end
