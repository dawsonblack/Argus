defmodule Argus.DeviceCommunication.CommandPipeline do
  require Logger

  def write_payload(appliance, command_name, command_type, user_input \\ nil) do
    command = Argus.Homes.get_appliance_command_by_name_and_type(appliance, command_name, command_type)
    write_command_payload(appliance, command, user_input)
  end

  def write_command_payload(appliance, command, user_input \\ nil) do
    payload = %{
      mac_address: appliance.mac_address,
      command: command.command |> Jason.decode!() |> execute_pipeline(user_input)
    }

    case Map.get(appliance, :protocol) do
      "bluetooth" -> Map.put(payload, :uuid, command.uuid)
      "zigbee" -> Map.merge(payload, %{cluster: command.cluster, endpoint: command.endpoint})
      _ -> payload
    end
  end

  def read_payload(%{protocol: protocol} = appliance, command_name)
      when protocol in ["bluetooth", "zigbee"] do
    command = Argus.Homes.get_appliance_command_by_name_and_type(appliance, command_name, "read")
    read_command_payload(appliance, command)
  end

  def read_payload(appliance, _command_name), do: read_command_payload(appliance, nil)

  def read_command_payload(appliance, command) do
    case Map.get(appliance, :protocol) do
      "bluetooth" ->
        %{mac_address: appliance.mac_address, uuid: command.uuid, command: "read"}

      "zigbee" ->
        %{
          mac_address: appliance.mac_address,
          cluster: command.cluster,
          endpoint: command.endpoint,
          command_type: "read",
          command: command.attribute
        }

      _ ->
        %{mac_address: appliance.mac_address, command: "read"}
    end
  end

  def requires_value?(command) do
    case decode_command_pipeline(command) do
      {:ok, pipeline} -> not static_pipeline?(pipeline)
      {:error, _} -> true
    end
  end

  def validate_write_value(command, value) do
    with {:ok, pipeline} <- decode_command_pipeline(command),
         {:ok, value} <- validate_value_presence(pipeline, value),
         :ok <- validate_numeric_bounds(pipeline, value) do
      {:ok, value}
    end
  end

  defp decode_command_pipeline(%Argus.Homes.ApplianceCommand{command: command}) do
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

  def interpret_read(%{state_update: %{"data" => data}}, command) do
    decode_value(command, data)
  end

  def interpret_read(response, _command), do: response

  @doc "Interprets a device report using the appliance's configured read commands."
  def read_updates(appliance, read_commands, state, key \\ :name) do
    protocol = appliance.protocol

    case read_source(protocol, state) do
      {:ok, source, raw_value} ->
        read_commands
        |> Enum.filter(fn command ->
          command.command_type == "read" and command_source(protocol, command) == source
        end)
        |> Enum.reduce(%{}, fn command, properties ->
          case interpret_property(command, raw_value) do
            nil -> properties
            value -> Map.put(properties, Map.fetch!(command, key), value)
          end
        end)

      :error ->
        %{}
    end
  end

  defp read_source("bluetooth", %{"uuid" => uuid, "data" => value}) when is_binary(uuid) do
    {:ok, String.downcase(uuid), value}
  end

  defp read_source("zigbee", %{
         "endpoint" => endpoint,
         "cluster" => cluster,
         "data" => %{"attribute" => attribute, "value" => value}
       }) when is_integer(endpoint) and is_integer(cluster) and is_integer(attribute) do
    {:ok, {endpoint, cluster, attribute}, value}
  end

  defp read_source(_, _), do: :error

  defp command_source("bluetooth", %{uuid: uuid}) when is_binary(uuid), do: String.downcase(uuid)

  defp command_source("zigbee", command) do
    {command.endpoint, command.cluster, command.attribute}
  end

  defp command_source(_, _), do: nil

  defp interpret_property(command, raw_value) do
    decode_value(command.command, raw_value)
  rescue
    error ->
      Logger.warning(
        "Could not interpret appliance property #{command.name}: #{Exception.message(error)}"
      )
      nil
  end

  defp decode_value(command, raw_value) do
    command
    |> Jason.decode!()
    |> execute_pipeline(raw_value)
  end

  def appliance_topic(mac_address), do: "appliance:#{String.downcase(mac_address)}"
  def synchronous_appliance_topic(mac_address), do: "appliance-sync:#{String.downcase(mac_address)}"

  def send_command_to_device(payload) do
    topic = appliance_topic(payload.mac_address)

    :ok = Phoenix.PubSub.broadcast_from(
      Argus.PubSub,
      self(),
      topic,
      {:send_command, payload}
    )
  end

  # Both reads and writes use a correlated response. A write acknowledgment
  # is not an independent report of the resulting appliance state.
  def send_command_to_device_synchronously(payload, timeout \\ 5000) do
    topic = synchronous_appliance_topic(payload.mac_address)
    request_id = System.unique_integer([:positive, :monotonic])
    read? = payload[:command_type] == "read" or payload[:command] == "read"

    :ok = Phoenix.PubSub.subscribe(Argus.PubSub, topic)

    payload =
      payload
      |> Map.put(:synchronous, true)
      |> Map.put(:request_id, request_id)

    :ok = Phoenix.PubSub.broadcast_from(
      Argus.PubSub, self(), topic, {:send_command, payload}
    )

    try do
      receive do
        {:state_update, %{"request_id" => ^request_id}} = msg when read? -> msg
        {:command_result, %{"request_id" => ^request_id}} = msg -> msg
      after
        timeout ->
          Logger.warning(
            "Command pipeline: device #{payload.mac_address} request #{request_id} timed out after #{timeout} ms"
          )

          :timeout
      end
    after
      Phoenix.PubSub.unsubscribe(Argus.PubSub, topic)
    end
  end

  def publish_command_result(%{"mac_address" => mac, "request_id" => id} = result)
      when is_binary(mac) and is_integer(id) do
    status = result["status"]

    if status in ["failed", "timed_out"] do
      Logger.warning(
        "Command pipeline: device #{mac} request #{id} #{status}: #{inspect(result["error"])}"
      )
    end

    Phoenix.PubSub.broadcast_from(
      Argus.PubSub, self(), synchronous_appliance_topic(mac), {:command_result, result}
    )
  end

  def publish_command_result(_result), do: :ok

  # Workers can reject a request before it reaches the Python daemon.
  def publish_command_error(command, message) do
    request_id = Map.get(command, :request_id)

    unless is_integer(request_id) do
      Logger.warning("Command pipeline: device #{command.mac_address} rejected command: #{message}")
    end

    publish_command_result(%{
      "mac_address" => command.mac_address,
      "request_id" => request_id,
      "status" => "failed",
      "error" => message
    })

    Phoenix.PubSub.broadcast_from(
      Argus.PubSub, self(), appliance_topic(command.mac_address), {:error, message}
    )
  end

  def handshake_payload(appliance, command_name, command_type, user_input \\ nil) do
    case Argus.Homes.get_appliance_command_by_name_and_type(appliance, command_name, command_type) do
      nil ->
        %{
          mac_address: appliance.mac_address,
          uuid: nil,
          command: nil
        }

      cmd ->
        rf_command =
          cmd.command
          |> Jason.decode!()
          |> execute_pipeline(user_input)
        %{
          mac_address: appliance.mac_address,
          uuid: cmd.uuid,
          command: rf_command
        }
    end
  end

  defp execute_pipeline(pipeline_steps, initial_value) when is_list(pipeline_steps) do
    Enum.reduce(pipeline_steps, initial_value, fn
      [step | args], acc ->
        apply_pipeline_step(step, [acc] ++ args)
    end)
  end

  defp apply_pipeline_step(op, args) when is_list(args) do
    case Map.fetch(ops(), to_string(op)) do
      {:ok, function} -> function.(args)
      :error -> raise ArgumentError, "Unknown operation: #{inspect(op)}"
    end
  end

  defp ops do
    %{
      "static"   => fn [_, b]    -> b end,
      "lookup"   => fn [value, pairs] ->
        pairs
        |> Map.new(fn [key, result] -> {key, result} end)
        |> Map.get(value)
      end,

      "add"      => fn [a, b]    -> a + b end,
      "sub"      => fn [a, b]    -> a - b end,
      "mul"      => fn [a, b]    -> a * b end,
      "div"      => fn [a, b]    -> div(a, b) end,

      "gt"       => fn [a, b]    -> a > b end,
      "lt"       => fn [a, b]    -> a < b end,
      "eq"       => fn [a, b]    -> a == b end,

      "and"      => fn [a, b]    -> a and b end,
      "or"       => fn [a, b]    -> a or b end,
      "not"      => fn [a]       -> not a end,

      "hex"      => fn [a]       -> Integer.to_string(a, 16) end,
      "int"      => fn [a, b]    -> String.to_integer(a, b) end,
      "max"      => fn [a, b]    -> max(a, b) end,
      "min"      => fn [a, b]    -> min(a, b) end,

      "list"     => fn args      -> args end,
      "reverse"  => fn args      -> Enum.reverse(args) end,
      "append"   => fn [a, b]    -> a ++ [b] end,
      "prepend"  => fn [a, b]    -> b ++ [a] end,
      "slice"    => fn [a, b, c] -> Enum.slice(a, b..c) end,

      "substr"   => fn [a, b, c] -> String.slice(a, b, c) end,
      "charat"   => fn [a, b]    -> String.at(a, b) end,

      "bytearr"  => fn [a]       -> :erlang.list_to_binary(a) end,
      "ifelse"   => fn [a, b, c] -> if a, do: b, else: c end
    }
  end
end
