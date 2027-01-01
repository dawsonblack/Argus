defmodule Argus.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      ArgusWeb.Telemetry,
      Argus.Repo,
      {DNSCluster, query: Application.get_env(:argus, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Argus.PubSub},
      # Start the Finch HTTP client for sending emails
      {Finch, name: Argus.Finch},
      ArgusWeb.Endpoint,

      {Registry, keys: :unique, name: Argus.DeviceRegistry},
      Argus.Assistant
    ] ++ device_workers()

    opts = [strategy: :one_for_one, name: Argus.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    ArgusWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp device_workers do
    cond do
      not Application.get_env(:argus, :start_device_workers, true) ->
        []

      Application.get_env(:argus, :simulate_devices, false) ->
        [{Argus.DeviceCommunication.SimulatedWorker, :all}]

      true ->
        [
          Argus.DeviceCommunication.BluetoothSupervisor,
          Argus.DeviceCommunication.ZigbeeWorker
        ]
    end
  end
end
