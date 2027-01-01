defmodule Argus.Homes.CellTypes do
  @moduledoc """
  Defines the command contracts for the supported appliance cell types.

  Each role maps to the command type required to fulfill it. Names remain
  appliance-specific; the role determines the command's structural purpose.
  """

  @definitions %{
    "switch" => %{
      "activate" => "write",
      "deactivate" => "write",
      "activation_state" => "read"
    },
    "slider" => %{
      "set_value" => "write",
      "value" => "read"
    }
  }

  def types, do: Map.keys(@definitions)

  def definition(type), do: Map.fetch(@definitions, type)

  def command_type(type, role) do
    with {:ok, roles} <- definition(type) do
      Map.fetch(roles, role)
    end
  end
end
