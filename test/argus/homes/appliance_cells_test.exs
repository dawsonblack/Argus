defmodule Argus.Homes.ApplianceCellsTest do
  use Argus.DataCase, async: true

  alias Argus.Homes
  alias Argus.Homes.{ApplianceCell, ApplianceCommand, CellTypes}

  setup do
    {:ok, home} = Homes.create_home(%{name: "Cell test home", address: "address"})

    {:ok, appliance} =
      Homes.create_appliance(home, %{
        name: "Cell test appliance",
        mac_address: "00:00:00:00:00:01",
        protocol: "zigbee"
      })

    %{home: home, appliance: appliance}
  end

  test "switch and slider contracts distinguish command roles from names" do
    assert Enum.sort(CellTypes.types()) == ["slider", "switch"]
    assert CellTypes.command_type("switch", "activate") == {:ok, "write"}
    assert CellTypes.command_type("switch", "deactivate") == {:ok, "write"}
    assert CellTypes.command_type("switch", "activation_state") == {:ok, "read"}
    assert CellTypes.command_type("slider", "set_value") == {:ok, "write"}
    assert CellTypes.command_type("slider", "value") == {:ok, "read"}
    assert CellTypes.command_type("switch", "set_value") == :error
    assert CellTypes.definition("unknown") == :error
  end

  test "creates a complete switch with appliance-specific names", %{appliance: appliance} do
    assert {:ok, %ApplianceCell{} = cell} =
             Homes.create_appliance_cell(appliance, %{type: "switch"}, switch_commands())

    assert cell.appliance_id == appliance.id
    assert cell.type == "switch"
    assert length(cell.appliance_commands) == 3

    active = Homes.get_cell_command_by_role(cell, "activate")
    assert %ApplianceCommand{name: "lock", command_type: "write"} = active

    assert active.appliance_id == appliance.id
    assert active.appliance_cell_id == cell.id
    assert active.command == Jason.encode!(["static", [1]])

    assert %ApplianceCommand{name: "unlock", command_type: "write"} =
             Homes.get_cell_command_by_role(cell, "deactivate")

    assert %ApplianceCommand{name: "lock status", command_type: "read"} =
             Homes.get_cell_command_by_role(cell, "activation_state")

    # Existing appliance-wide lookups still see cell-owned commands.
    assert Homes.get_appliance_command_by_name_and_type(appliance, "lock", "write").id ==
             active.id
  end

  test "an appliance can compose cells and retain direct commands", %{appliance: appliance} do
    assert {:ok, switch} =
             Homes.create_appliance_cell(appliance, %{type: "switch"}, switch_commands())

    assert {:ok, slider} =
             Homes.create_appliance_cell(appliance, %{type: "slider"}, slider_commands())

    assert {:ok, second_switch} =
             Homes.create_appliance_cell(appliance, %{type: "switch"}, switch_commands())

    assert %ApplianceCommand{name: "brightness", command_type: "read"} =
             Homes.get_cell_command_by_role(slider, "value")

    assert %ApplianceCommand{name: "brightness", command_type: "write"} =
             Homes.get_cell_command_by_role(slider, "set_value")

    assert {:ok, raw_read} =
             Homes.create_appliance_command(appliance, command("temperature", "read", nil))

    assert {:ok, raw_write} =
             Homes.create_appliance_command(appliance, command("reset", "write", nil))

    assert {:ok, lifecycle} =
             Homes.create_appliance_command(appliance, command("handshake", "lifecycle", nil))

    assert Enum.all?([raw_read, raw_write, lifecycle], fn raw ->
             is_nil(raw.appliance_cell_id) and is_nil(raw.role)
           end)

    assert Enum.map(Homes.list_appliance_cells(appliance), & &1.id) ==
             [switch.id, slider.id, second_switch.id]

    assert MapSet.new(Enum.map(Homes.list_direct_appliance_commands(appliance), & &1.id)) ==
             MapSet.new([raw_read.id, raw_write.id, lifecycle.id])

    assert length(Homes.list_commands_of_type_in_appliance(appliance, "write")) == 6
  end

  test "rejects unknown cell types", %{appliance: appliance} do
    assert {:error, changeset} =
             Homes.create_appliance_cell(appliance, %{type: "unknown"}, switch_commands())

    assert %{type: [_ | _]} = errors_on(changeset)
    assert_no_cells_or_commands(appliance)
  end

  test "rejects incomplete, duplicate or extra roles atomically", %{appliance: appliance} do
    [activate, deactivate, state] = switch_commands()

    for commands <- [
          [],
          [activate, deactivate],
          [activate, activate, state],
          [activate, deactivate, state, activate]
        ] do
      assert {:error, %Ecto.Changeset{} = changeset} =
               Homes.create_appliance_cell(appliance, %{type: "switch"}, commands)

      refute changeset.valid?
      assert_no_cells_or_commands(appliance)
    end
  end

  test "rejects a role from a different cell type", %{appliance: appliance} do
    [set, value] = slider_commands()

    assert {:error, changeset} =
             Homes.create_appliance_cell(appliance, %{type: "slider"}, [
               %{set | role: "activate"},
               value
             ])

    refute changeset.valid?
    assert_no_cells_or_commands(appliance)
  end

  test "rejects missing roles, wrong command types and missing names",
       %{appliance: appliance} do
    [activate, deactivate, state] = switch_commands()

    for invalid <- [
          %{activate | role: nil},
          %{activate | command_type: "read"},
          %{activate | command_type: "lifecycle"},
          %{activate | name: nil},
          %{activate | name: " "}
        ] do
      assert {:error, changeset} =
               Homes.create_appliance_cell(appliance, %{type: "switch"}, [
                 invalid,
                 deactivate,
                 state
               ])

      refute changeset.valid?
      assert_no_cells_or_commands(appliance)
    end
  end

  describe "database integrity" do
    test "rejects a role on a direct command even without the context", %{appliance: appliance} do
      changeset =
        raw_command(appliance, nil, "activate", "write")
        |> change()
        |> check_constraint(:role, name: :appliance_commands_role_attachment_valid)

      assert {:error, _} = Repo.insert(changeset, mode: :savepoint)
    end

    test "rejects a cell command without a role", %{appliance: appliance} do
      {:ok, cell} =
        Homes.create_appliance_cell(appliance, %{type: "switch"}, switch_commands())

      changeset =
        raw_command(appliance, cell, nil, "write")
        |> change()
        |> check_constraint(:role, name: :appliance_command_role_valid)
        |> check_constraint(:role, name: :appliance_commands_role_attachment_valid)

      assert {:error, _} = Repo.insert(changeset, mode: :savepoint)
    end

    test "rejects a role paired with the wrong command type", %{appliance: appliance} do
      {:ok, cell} =
        Homes.create_appliance_cell(appliance, %{type: "switch"}, switch_commands())

      changeset =
        raw_command(appliance, cell, "activate", "read")
        |> change()
        |> check_constraint(:role, name: :appliance_command_role_valid)

      assert {:error, _} = Repo.insert(changeset, mode: :savepoint)
    end

    test "rejects duplicate roles within a cell", %{appliance: appliance} do
      {:ok, cell} =
        Homes.create_appliance_cell(appliance, %{type: "switch"}, switch_commands())

      changeset =
        raw_command(appliance, cell, "activate", "write")
        |> change()
        |> unique_constraint(:role, name: :appliance_commands_cell_role_index)

      assert {:error, _} = Repo.insert(changeset, mode: :savepoint)
    end

    test "rejects a cell owned by another appliance", %{home: home, appliance: appliance} do
      {:ok, other} =
        Homes.create_appliance(home, %{
          name: "Other appliance",
          mac_address: "00:00:00:00:00:02",
          protocol: "zigbee"
        })

      {:ok, cell} =
        Homes.create_appliance_cell(appliance, %{type: "switch"}, switch_commands())

      # Change an existing command rather than insert a duplicate role, so the
      # composite foreign key is the only constraint being exercised.
      changeset =
        cell
        |> Homes.get_cell_command_by_role("activate")
        |> change(appliance_id: other.id)
        |> foreign_key_constraint(:appliance_cell_id, name: :appliance_commands_cell_owner_fkey)

      assert {:error, _} = Repo.update(changeset, mode: :savepoint)
    end
  end

  defp switch_commands do
    [
      command("lock", "write", "activate"),
      command("unlock", "write", "deactivate"),
      command("lock status", "read", "activation_state")
    ]
  end

  defp slider_commands do
    [
      command("brightness", "write", "set_value"),
      command("brightness", "read", "value")
    ]
  end

  defp command(name, command_type, role) do
    %{name: name, command_type: command_type, role: role, command: ["static", [1]]}
  end

  defp raw_command(appliance, cell, role, command_type) do
    %ApplianceCommand{
      appliance_id: appliance.id,
      appliance_cell_id: if(cell, do: cell.id),
      name: "raw command",
      command: Jason.encode!(["static", [1]]),
      command_type: command_type,
      role: role
    }
  end

  defp assert_no_cells_or_commands(appliance) do
    assert Homes.list_appliance_cells(appliance) == []

    for type <- ["read", "write", "lifecycle"] do
      assert Homes.list_commands_of_type_in_appliance(appliance, type) == []
    end
  end
end
