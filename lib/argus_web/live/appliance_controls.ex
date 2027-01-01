defmodule ArgusWeb.ApplianceControls do
  @moduledoc false

  import Phoenix.Component, only: [assign: 2, assign_new: 3]
  require Logger
  alias Argus.DeviceCommunication.CommandPipeline

  def command(cell, role), do: Enum.find(cell.appliance_commands, &(&1.role == role))

  def label(command), do: String.capitalize(command.name)

  def protocol_label("bluetooth"), do: "Bluetooth"
  def protocol_label("zigbee"), do: "Zigbee"
  def protocol_label(other), do: other || "Protocol unknown"

  def effective_value(reported, nil), do: reported
  def effective_value(_reported, requested), do: requested

  def report_value(nil), do: nil
  def report_value({_revision, value}), do: value

  # Only a fresh report for this cell can confirm its pending request, even
  # when the newly reported value is the same as the previous one.
  def update_cell(socket, assigns, report, value) do
    requested = socket.assigns[:requested]

    requested =
      if report != socket.assigns[:report] and requested == value, do: nil, else: requested

    socket
    |> assign(assigns)
    |> assign_new(:notice, fn -> nil end)
    |> assign(report: report, reported: value, requested: requested)
  end

  def request(socket, command, input, requested) do
    case dispatch(socket.assigns.appliance, command, input) do
      :ok -> assign(socket, requested: requested, notice: nil)
      {:error, _} -> assign(socket, notice: error_message(command))
    end
  end

  def dispatch(appliance, command, input) do
    with {:ok, value} <- CommandPipeline.validate_write_value(command, input) do
      CommandPipeline.write_command_payload(appliance, command, value)
      |> CommandPipeline.send_command_to_device()
    end
  rescue
    error ->
      Logger.warning("Appliance command #{command.id} rejected: #{Exception.message(error)}")
      {:error, :invalid_command}
  end

  def error_message(command), do: "Could not send #{label(command)}. Check the command value."

  def display_value(nil), do: "—"
  def display_value(value) when is_binary(value), do: value
  def display_value(value), do: inspect(value)
end
