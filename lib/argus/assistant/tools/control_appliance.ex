defmodule Argus.Assistant.Tools.ControlAppliance do
  alias Argus.DeviceCommunication.CommandPipeline
  alias Argus.Homes
  alias Argus.Homes.ApplianceCommand
  alias Argus.Repo

  def control_appliance(arguments, home_slug \\ "house")

  def control_appliance(arguments, home_slug) when is_map(arguments) do
    with {:ok, appliance, command} <- resolve_command(arguments, home_slug, "write"),
         {:ok, value} <- validate_value(command, normalize_value(arguments["value"])),
         {:ok, payload} <- build_payload(appliance, command, value),
         {:ok, status} <- write_value(payload) do
      result(appliance, command, value)
      |> Map.put("status", status)
    else
      {:error, reason} -> error(reason)
    end
  end

  def control_appliance(_arguments, _home_slug), do: error(:invalid_arguments)

  def read_appliance(arguments, home_slug \\ "house")

  def read_appliance(arguments, home_slug) when is_map(arguments) do
    with {:ok, appliance, command} <- resolve_command(arguments, home_slug, "read"),
         {:ok, value} <- read_value(appliance, command) do
      result(appliance, command, value)
    else
      {:error, reason} -> error(reason)
    end
  end

  def read_appliance(_arguments, _home_slug), do: error(:invalid_arguments)

  defp resolve_command(
         %{"appliance_name" => appliance_name, "space" => space, "command" => name},
         home_slug,
         type
       )
       when is_binary(appliance_name) and appliance_name != "" and
              (is_nil(space) or (is_binary(space) and space != "")) and
              is_binary(name) and name != "" do
    with {:ok, home} <- get_home(home_slug),
         {:ok, appliance} <- get_appliance(home, appliance_name, space),
         {:ok, command} <- get_command(appliance, name, type) do
      {:ok, appliance, command}
    end
  end

  defp resolve_command(_arguments, _home_slug, _type), do: {:error, :invalid_target}

  defp get_home(home_slug) do
    case Homes.get_home_by_slug(home_slug) do
      nil -> {:error, {:home_not_found, home_slug}}
      home -> {:ok, home}
    end
  end

  defp get_appliance(home, name, space) do
    parent =
      if is_nil(space) do
        home
      else
        Homes.get_space_by_slug(home, Slug.slugify(space))
      end

    case parent && Homes.get_appliance_by_slug(parent, Slug.slugify(name)) do
      nil -> {:error, {:appliance_not_found, name, space}}
      appliance -> {:ok, Repo.preload(appliance, :space)}
    end
  end

  defp get_command(appliance, name, type) do
    case Homes.get_appliance_command_by_name_and_type(appliance, name, type) do
      nil -> {:error, {:command_not_found, name, type}}
      command -> {:ok, command}
    end
  rescue
    Ecto.MultipleResultsError -> {:error, :ambiguous_appliance_command}
  end

  defp result(appliance, command, value) do
    %{
      "ok" => true,
      "appliance" => appliance.name,
      "space" => appliance.space && appliance.space.name,
      "command" => command.name,
      "value" => value
    }
  end

  defp error(reason) do
    status = if reason in [:read_timeout, :write_timeout], do: "timed_out", else: "failed"
    %{"ok" => false, "status" => status, "error" => format_error(reason)}
  end

  defp write_value(payload) do
    case CommandPipeline.send_command_to_device_synchronously(payload) do
      {:command_result, %{"status" => status}} when status in ["acknowledged", "dispatched"] ->
        {:ok, status}

      {:command_result, %{"status" => "failed", "error" => message}} ->
        {:error, {:device_error, message}}

      {:command_result, %{"status" => "timed_out"}} ->
        {:error, :write_timeout}

      :timeout ->
        {:error, :write_timeout}

      _ ->
        {:error, :invalid_device_response}
    end
  end

  defp read_value(appliance, command) do
    payload = CommandPipeline.read_payload(appliance, command.name)

    case CommandPipeline.send_command_to_device_synchronously(payload) do
      {:state_update, state} ->
        case CommandPipeline.read_updates(appliance, [command], state)
             |> Map.fetch(command.name) do
          {:ok, value} -> {:ok, value}
          :error -> {:error, :read_failed}
        end

      {:command_result, %{"status" => "failed", "error" => message}} ->
        {:error, {:device_error, message}}

      {:command_result, %{"status" => "timed_out"}} ->
        {:error, :read_timeout}

      :timeout ->
        {:error, :read_timeout}

      _ ->
        {:error, :invalid_device_response}
    end
  end

  defp normalize_value(nil), do: nil
  defp normalize_value(value) when is_float(value) and value == trunc(value), do: trunc(value)
  defp normalize_value(value) when is_number(value), do: value

  defp normalize_value(value) when is_binary(value) do
    value =
      value
      |> String.trim()
      |> String.replace_suffix("%", "")
      |> String.trim_trailing()

    case Integer.parse(value) do
      {integer, ""} ->
        integer

      _ ->
        case Float.parse(value) do
          {float, ""} -> normalize_value(float)
          _ -> value
        end
    end
  end

  defp normalize_value(value), do: value

  # Value validation

  defp validate_value(command, value) do
    with {:ok, pipeline} <- decode_command_pipeline(command),
         {:ok, value} <- validate_value_presence(pipeline, value),
         :ok <- validate_numeric_bounds(pipeline, value) do
      {:ok, value}
    end
  end

  defp decode_command_pipeline(%ApplianceCommand{command: command}) do
    case Jason.decode(command) do
      {:ok, pipeline} when is_list(pipeline) -> {:ok, pipeline}
      {:ok, _other} -> {:error, :invalid_command_pipeline}
      {:error, reason} -> {:error, {:invalid_command_pipeline, reason}}
    end
  end

  defp validate_value_presence(pipeline, value) do
    if static_pipeline?(pipeline) do
      if is_nil(value) do
        {:ok, nil}
      else
        {:error, :value_provided_for_static_command}
      end
    else
      if is_nil(value) do
        {:error, :value_required}
      else
        {:ok, value}
      end
    end
  end

  defp static_pipeline?([["static" | _] | _]), do: true
  defp static_pipeline?(_pipeline), do: false

  # The current command-pipeline convention uses:
  #   ["max", n] as a lower clamp
  #   ["min", n] as an upper clamp
  #
  # Validate those bounds before execution so invalid values fail instead of
  # being silently clamped.
  defp validate_numeric_bounds(_pipeline, nil), do: :ok

  defp validate_numeric_bounds(pipeline, value) do
    lower_bound =
      pipeline
      |> bound_values("max")
      |> Enum.max(fn -> nil end)

    upper_bound =
      pipeline
      |> bound_values("min")
      |> Enum.min(fn -> nil end)

    cond do
      (not is_nil(lower_bound) or not is_nil(upper_bound)) and not is_number(value) ->
        {:error, :numeric_value_required}

      not is_nil(lower_bound) and value < lower_bound ->
        {:error, {:value_below_minimum, value, lower_bound}}

      not is_nil(upper_bound) and value > upper_bound ->
        {:error, {:value_above_maximum, value, upper_bound}}

      true ->
        :ok
    end
  end

  defp bound_values(pipeline, operation) do
    pipeline
    |> Enum.flat_map(fn
      [^operation, bound] when is_number(bound) -> [bound]
      _ -> []
    end)
  end

  # Payload construction doubles as the final compatibility check. If a value
  # has the wrong type for a command pipeline, the pipeline raises and the tool
  # fails without sending anything.
  defp build_payload(appliance, command, value) do
    try do
      {:ok, CommandPipeline.write_payload(appliance, command.name, "write", value)}
    rescue
      error ->
        {:error, {:command_value_rejected, Exception.message(error)}}
    catch
      kind, reason ->
        {:error, {:command_value_rejected, "#{kind}: #{inspect(reason)}"}}
    end
  end

  defp format_error(:invalid_arguments), do: "Tool arguments must be an object."

  defp format_error(:invalid_target),
    do: "Provide the exact appliance_name, space (null for a whole-home appliance), and command name."

  defp format_error(:read_failed), do: "Could not interpret the appliance response."
  defp format_error(:read_timeout), do: "The appliance did not respond to the read."
  defp format_error(:write_timeout), do: "No write acknowledgment received; the action may have occurred."
  defp format_error(:invalid_device_response), do: "Unexpected device response."
  defp format_error({:device_error, message}), do: "Device error: #{message}"

  defp format_error(:ambiguous_appliance_command),
    do: "The appliance has duplicate matching commands."

  defp format_error(:value_required), do: "The selected command requires a value."
  defp format_error(:numeric_value_required), do: "The selected command requires a numeric value."

  defp format_error(:value_provided_for_static_command),
    do: "The selected command does not accept a value."

  defp format_error(:invalid_command_pipeline),
    do: "The selected command has an invalid command pipeline."

  defp format_error({:home_not_found, slug}),
    do: "Home #{inspect(slug)} was not found."

  defp format_error({:appliance_not_found, name, space}),
    do: "Appliance #{inspect(name)} in space #{inspect(space)} was not found in this home."

  defp format_error({:command_not_found, name, type}),
    do: "The selected appliance does not support the #{type} command #{inspect(name)}."

  defp format_error({:value_below_minimum, value, minimum}),
    do: "Value #{inspect(value)} is below the command minimum of #{inspect(minimum)}."

  defp format_error({:value_above_maximum, value, maximum}),
    do: "Value #{inspect(value)} is above the command maximum of #{inspect(maximum)}."

  defp format_error({:invalid_command_pipeline, _reason}),
    do: "The selected command has an invalid command pipeline."

  defp format_error({:command_value_rejected, reason}),
    do: "The selected command rejected the supplied value: #{reason}"

  defp format_error(reason), do: inspect(reason)
end
