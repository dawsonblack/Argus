defmodule Argus.SimulatedWriteResponder do
  @moduledoc false
  alias Argus.DeviceCommunication.CommandPipeline

  # Simulate a device acknowledging a write, without interfering with the
  # test-specific read responders. Forward the actual write payload for the
  # existing assertions; the request ID and synchronous flag are transport metadata.
  def start(devices) do
    parent = self()

    pid =
      spawn_link(fn ->
        monitor = Process.monitor(parent)

        for device <- devices do
          Phoenix.PubSub.subscribe(
            Argus.PubSub,
            CommandPipeline.synchronous_appliance_topic(device.mac_address)
          )
        end

        send(parent, {:write_responder_ready, self()})
        loop(parent, monitor)
      end)

    receive do
      {:write_responder_ready, ^pid} -> pid
    after
      1000 -> raise "Simulated write responder did not start"
    end
  end

  defp loop(parent, monitor) do
    receive do
      {:send_command, %{request_id: request_id, mac_address: mac} = payload} ->
        unless payload[:command_type] == "read" or payload[:command] == "read" do
          send(parent, {:send_command, Map.drop(payload, [:request_id, :synchronous])})

          CommandPipeline.publish_command_result(%{
            "mac_address" => mac,
            "request_id" => request_id,
            "status" => "acknowledged"
          })
        end

        loop(parent, monitor)

      {:DOWN, ^monitor, :process, ^parent, _reason} ->
        :ok

      _ ->
        loop(parent, monitor)
    end
  end
end
