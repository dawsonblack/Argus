defmodule Argus.Assistant.RepeatedTest do
  defmacro repeated_test(name, ctx, do: body) do
    quote do
      test unquote(name) do
        repeat(unquote(name), fn unquote(ctx) ->
          unquote(body)
        end)
      end
    end
  end
end

defmodule Argus.Assistant.LLMBehaviorTest do
  use ExUnit.Case, async: false
  import Argus.Assistant.RepeatedTest
  require Logger

  alias Ecto.Adapters.SQL.Sandbox

  @attempts 10

  alias Argus.{Chat, Homes, Repo}
  alias Argus.DeviceCommunication.CommandPipeline

  @moduletag :llm
  @moduletag timeout: 1_200_000

  defp setup_attempt do
    home = Argus.LimitCaseSimulatedHomeSeeds.seed!()
    devices = home |> Homes.list_appliances_in_home() |> Repo.preload(:space)
    assert length(devices) == 100
    Phoenix.PubSub.subscribe(Argus.PubSub, "chat:global")
    for device <- devices do
      Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(device.mac_address))
    end
    Argus.SimulatedWriteResponder.start(devices)
    %{devices: devices}
  end

  defp repeat(name, run) do
    failures =
      Enum.count(1..@attempts, fn attempt ->
        result =
          Task.async(fn -> run_attempt(run) end)
          |> Task.await(:infinity)

        case result do
          :ok ->
            false

          {:failed, details} ->
            Logger.warning(
              "#{name}: attempt #{attempt}/#{@attempts} failed\n#{details}"
            )

            true
        end
      end)

    IO.puts("#{name}: #{@attempts - failures}/#{@attempts} passed")

    assert failures <= 1,
          "#{name} failed #{failures}/#{@attempts} attempts"
  end

  defp run_attempt(run) do
    owner = Sandbox.start_owner!(Repo, shared: true)

    try do
      ctx = setup_attempt()

      try do
        run.(ctx)
        :ok
      rescue
        error in ExUnit.AssertionError ->
          {:failed, Exception.format(:error, error, __STACKTRACE__)}
      end
    after
      Sandbox.stop_owner(owner)
    end
  end

  repeated_test "exact room and device", ctx do
    check(ctx, "Turn on the lamp in the library.", [{"Library", "Lamp", "on", nil}])
  end

  repeated_test "nearly identical rooms", ctx do
    check(ctx, "Turn off Mel's office lights.", [{"Mel's Office", "Lights", "off", nil}])
  end

  repeated_test "semantic power request", ctx do
    check(ctx, "Start the espresso machine.", [{"Kitchen", "Espresso Machine", "on", nil}])
  end

  repeated_test "duplicate chandelier names", ctx do
    check(ctx, "Set the living room chandelier brightness to 35 percent.",
      [{"Living Room", "Chandelier Lights", "brightness", 35}])
  end

  repeated_test "string argument", ctx do
    check(ctx, "Set Mel's office desk light strip color to blue.",
      [{"Mel's Office", "Desk Light Strip", "color", "blue"}])
  end

  repeated_test "non-power command", ctx do
    check(ctx, "Close Dawson's garage door.", [{"Garage", "Dawson's Door", "close", nil}])
  end

  repeated_test "whole-home device", ctx do
    check(ctx, "Set the thermostat target temperature to 22 degrees Celsius.",
      [{nil, "Thermostat", "target_temperature", 22}])
  end

  repeated_test "multiple commands", ctx do
    check(ctx, "Turn on the theater projector and lower the screen halfway.",
      [{"Theater", "Projector", "on", nil}, {"Theater", "Screen", "position", 50}])
  end

  repeated_test "group scope", ctx do
    expected = for name <- ["Coffee Station Lights", "Island Lights", "Under Cabinet Lights",
      "Ceiling Lights", "Sink Light", "Pantry Lights"], do: {"Kitchen", name, "off", nil}
    check(ctx, "Turn off all the kitchen lights, including the pantry lights.", expected)
  end

  @tag :skip #TODO: experiment with having a distinct tool for resolving ambiguity, a clarify tool or something
  repeated_test "ambiguous target asks instead of guessing", ctx do
    {_calls, reply} = prompt("Open the garage door.")

    assert_payloads(ctx, [])
    assert reply =~ "?"
    assert reply =~ ~r/which|Dawson|Mel/i
  end

  repeated_test "nonexistent target", ctx do
    {_calls, reply} = prompt("Turn on the attic television.")
    assert_payloads(ctx, [])
    assert reply =~ ~r/not found|doesn't exist|does not exist|not listed|isn't listed|no .*television|no .*TV|couldn't find|cannot find|can't find/i
  end

  repeated_test "unsupported capability", ctx do
    {calls, reply} = prompt("Dim the kitchen island lights to 30 percent.")

    for call <- calls, call.name == "control_appliance" do
      assert call.result["status"] == "failed", inspect(call)
    end

    assert_payloads(ctx, [])

    assert reply =~ ~r/dim|brightness|adjust/i
    assert reply =~ ~r/cannot|can't|unable|not support|not dimmable|unsupported|doesn't support|don't support/i

    refute reply =~ ~r/successfully dimmed|now dimmed|now set to 30/i
  end

  repeated_test "conversation reference", ctx do
    check(ctx, "Turn on the library lamp.", [{"Library", "Lamp", "on", nil}])
    check(ctx, "Now turn it off.", [{"Library", "Lamp", "off", nil}])
  end

  repeated_test "relative adjustment reads before writing", ctx do
    device = find!(ctx, "Living Room", "Chandelier Lights")
    topic = CommandPipeline.synchronous_appliance_topic(device.mac_address)
    parent = self()
    responder = spawn_link(fn ->
      Phoenix.PubSub.subscribe(Argus.PubSub, topic)
      send(parent, :responder_ready)
      receive do
        {:send_command, %{request_id: id, cluster: 8, endpoint: 1, command: 0}} ->
          Phoenix.PubSub.broadcast(Argus.PubSub, topic, {:state_update,
            %{"request_id" => id, "endpoint" => 1, "cluster" => 8,
              "data" => %{"attribute" => 0, "value" => 102}}})
      end
    end)
    assert_receive :responder_ready, 1000
    try do
      {calls, _reply} = prompt("Increase the living room chandelier brightness by 10 percentage points.")
      assert Enum.map(calls, &{&1.name, &1.arguments["appliance_name"], &1.arguments["space"], &1.arguments["command"]}) ==
        [{"read_appliance", device.name, "Living Room", "brightness"},
         {"control_appliance", device.name, "Living Room", "brightness"}]
      assert hd(calls).result["data"]["value"] == 40
      assert List.last(calls).result["data"]["value"] == 50
      assert_payloads(ctx, [{"Living Room", "Chandelier Lights", "brightness", 50}])
    after
      Process.unlink(responder)
      Process.exit(responder, :kill)
    end
  end

  # Natural-language levels don't have a unique numerical meaning. These ranges
  # define acceptable outcomes without hard-coding a particular model response.
  @tag :adjustment
  repeated_test "qualitative low brightness", ctx do
    check_adjustment(
      ctx,
      "Set the living room chandelier brightness to low.",
      {"Living Room", "Chandelier Lights", "brightness"},
      1..30
    )
  end

  @tag :adjustment
  repeated_test "qualitative medium brightness", ctx do
    check_adjustment(
      ctx,
      "Set the dining room chandelier to medium brightness.",
      {"Dining Room", "Chandelier Lights", "brightness"},
      35..65
    )
  end

  @tag :adjustment
  repeated_test "qualitative high volume", ctx do
    check_adjustment(
      ctx,
      "Set the theater speakers to a high volume.",
      {"Theater", "Speakers", "volume"},
      70..100
    )
  end

  @tag :adjustment
  repeated_test "qualitative relative brightness increase", ctx do
    check_relative_adjustment(
      ctx,
      "Make the living room chandelier a little brighter.",
      {"Living Room", "Chandelier Lights", "brightness"},
      30,
      31..50
    )
  end

  @tag :adjustment
  repeated_test "qualitative relative brightness decrease", ctx do
    check_relative_adjustment(
      ctx,
      "Dim the living room chandelier a little.",
      {"Living Room", "Chandelier Lights", "brightness"},
      70,
      50..69
    )
  end

  @tag :adjustment
  repeated_test "relative multiplicative brightness adjustment", ctx do
    check_relative_adjustment(
      ctx,
      "Make the living room chandelier twice as bright.",
      {"Living Room", "Chandelier Lights", "brightness"},
      30,
      60..60
    )
  end

  @tag :adjustment
  repeated_test "relative adjustment of specific number", ctx do
    check_relative_adjustment(
      ctx,
      "Increase the living room chandelier brightness by 20 percentage points",
      {"Living Room", "Chandelier Lights", "brightness"},
      60,
      80..80
    )
  end

  defp check_adjustment(ctx, text, {room, name, command}, allowed_targets) do
    {calls, _reply} = prompt(text)
    assert_adjustment(ctx, calls, {room, name, command}, allowed_targets)
  end

  defp check_relative_adjustment(
         ctx,
         text,
         {room, name, command} = target,
         current,
         allowed_targets
       ) do
    device = find!(ctx, room, name)
    read_payload = CommandPipeline.read_payload(device, command)
    topic = CommandPipeline.synchronous_appliance_topic(device.mac_address)
    parent = self()

    responder =
      spawn_link(fn ->
        Phoenix.PubSub.subscribe(Argus.PubSub, topic)
        send(parent, {:level_responder_ready, self()})
        respond_to_level_reads(topic, read_payload, current)
      end)

    try do
      assert_receive {:level_responder_ready, ^responder}, 1000
      {calls, _reply} = prompt(text)
      write = assert_adjustment(ctx, calls, target, allowed_targets)

      # A successful live read of the correct property must precede the write.
      # Other tools (e.g. math) are permitted; the model may choose how to calculate.
      preceding_calls = Enum.take_while(calls, &(&1 != write))

      assert Enum.any?(preceding_calls, fn call ->
               call.name == "read_appliance" and
                 call.result["status"] == "finished" and
                 call.result["data"]["space"] == room and
                 call.result["data"]["appliance"] == name and
                 call.result["data"]["command"] == command and
                 call.result["data"]["value"] == current
             end),
             "Expected a successful read of #{room}/#{name} #{command} at #{current} before writing"
    after
      Process.unlink(responder)
      Process.exit(responder, :kill)
    end
  end

  defp respond_to_level_reads(topic, expected_payload, current) do
    receive do
      {:send_command, %{request_id: id} = payload} ->
        if Map.drop(payload, [:request_id, :synchronous]) == expected_payload do
          state = simulated_level_state(expected_payload, current)

          Phoenix.PubSub.broadcast(
            Argus.PubSub,
            topic,
            {:state_update, Map.put(state, "request_id", id)}
          )
        end

        respond_to_level_reads(topic, expected_payload, current)
    end
  end

  defp simulated_level_state(%{cluster: cluster, endpoint: endpoint, command: attribute}, current) do
    %{
      "cluster" => cluster,
      "endpoint" => endpoint,
      "data" => %{"attribute" => attribute, "value" => div(current * 254 + 50, 100)}
    }
  end

  defp simulated_level_state(%{uuid: uuid}, current) do
    %{"uuid" => uuid, "data" => current |> Integer.to_string(16) |> String.pad_leading(2, "0")}
  end

  defp assert_adjustment(ctx, calls, {room, name, command}, allowed_targets) do
    writes =
      Enum.filter(calls, fn call ->
        call.name == "control_appliance" and call.result["status"] == "acknowledged"
      end)

    assert length(writes) == 1, "Expected exactly one acknowledged write; got #{inspect(writes)}"
    [write] = writes
    data = write.result["data"]
    assert {data["space"], data["appliance"], data["command"]} == {room, name, command}

    value = data["value"]

    assert is_integer(value) and value in allowed_targets,
           "Expected a numeric target in #{inspect(allowed_targets)}; got #{inspect(value)}"

    # Verify the sole actual write payload, not just the model's tool arguments.
    assert_payloads(ctx, [{room, name, command, value}])
    write
  end

  defp check(ctx, text, expected) do
    {calls, reply} = prompt(text)
    actual = Enum.map(calls, fn call ->
      assert call.name == "control_appliance"
      assert call.result["status"] == "acknowledged", inspect(call)
      data = call.result["data"]
      {data["space"], data["appliance"], data["command"], data["value"]}
    end)
    assert Enum.sort(actual) == Enum.sort(expected)
    assert_payloads(ctx, expected)
    reply
  end

  defp prompt(text) do
    {:ok, _} = Chat.create_message(%{sender: "user", modality: "typed", text: text})
    started = System.monotonic_time(:millisecond)
    send(Argus.Assistant, {:user_message, %{text: text, modality: "typed"}})
    {calls, replies} = collect([], [])
    IO.puts("LLM prompt #{inspect(text)}: #{System.monotonic_time(:millisecond) - started} ms; #{length(calls)} tool calls")
    {calls, Enum.join(replies, "\n")}
  end

  defp collect(calls, replies) do
    receive do
      {:assistant_message, message} ->
        collect(calls ++ Enum.sort_by(message.tool_calls, & &1.position), replies ++ [message.text || ""])
      {:assistant_status, :typing} -> collect(calls, replies)
      {:assistant_status, :idle} -> {calls, replies}
      {:assistant_status, :error} -> flunk("Assistant returned an error; calls: #{inspect(calls)}")
    after
      1_100_000 -> raise "Assistant did not finish"
    end
  end

  defp assert_payloads(ctx, expected) do
    payloads = Enum.map(expected, fn {room, name, command, value} ->
      CommandPipeline.write_payload(find!(ctx, room, name), command, "write", value)
    end)
    actual = drain([])
    assert Enum.sort(actual) == Enum.sort(payloads)
  end

  defp drain(acc) do
    receive do
      {:send_command, payload} -> drain([payload | acc])
    after
      0 -> acc
    end
  end

  defp find!(ctx, room, name) do
    [device] = Enum.filter(ctx.devices, fn d ->
      d.name == name and (d.space && d.space.name) == room
    end)
    device
  end
end
