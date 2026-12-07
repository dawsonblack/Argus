defmodule ArgusWeb.SpaceLive do
  use ArgusWeb, :live_view
  import ArgusWeb.UIComponents
  alias Argus.Homes
  alias Argus.DeviceCommunication.CommandPipeline

  def mount(%{"home_slug" => home_slug, "space_slug" => space_slug}, _session, socket) do
    home = Homes.get_home_by_slug(home_slug)

    space =
      home
      |> Homes.get_space_by_slug(space_slug)
      |> Argus.Repo.preload(appliances: :appliance_commands)

    if connected?(socket), do: Enum.each(space.appliances, &subscribe_to_appliance/1)

    {:ok,
     socket
     |> assign(home: home)
     |> assign(space: space)
     |> assign(:show_add_form, false)
     |> assign(:show_settings, false)}
  end

  def handle_event("show_add_form", _params, socket) do
    {:noreply, assign(socket, show_add_form: true, show_settings: false)}
  end

  def handle_event("show_settings", _params, socket) do
    {:noreply, assign(socket, show_settings: true, show_add_form: false)}
  end

  def handle_info(:settings_closed, socket) do
    {:noreply, assign(socket, show_settings: false)}
  end

  def handle_info(:appliance_created, socket) do
    space =
      Argus.Repo.preload(socket.assigns.space, [appliances: :appliance_commands], force: true)

    Enum.each(space.appliances -- socket.assigns.space.appliances, &subscribe_to_appliance/1)
    {:noreply, assign(socket, space: space, show_add_form: false)}
  end

  def handle_info(:form_canceled, socket) do
    {:noreply, assign(socket, show_add_form: false)}
  end

  def handle_info({:state_update, %{"mac_address" => mac} = state}, socket) do
    case Enum.find(socket.assigns.space.appliances, &(&1.mac_address == mac)) do
      nil ->
        :ok

      appliance ->
        send_update(appliance_component(appliance), id: appliance.slug, state_update: state)
    end

    {:noreply, socket}
  end

  def handle_info(msg, socket) do
    IO.inspect(msg, label: "Unhandled pubsub msg in SpaceLive")
    {:noreply, socket}
  end

  defp subscribe_to_appliance(appliance) do
    Phoenix.PubSub.subscribe(Argus.PubSub, "appliance:#{appliance.mac_address}")

    Enum.each(Homes.list_commands_of_type_in_appliance(appliance, "read"), fn command ->
      CommandPipeline.read_payload(appliance, command.name)
      |> CommandPipeline.send_command_to_device()
    end)
  end

  defp appliance_component(%{type: :switch}), do: ArgusWeb.ApplianceSwitchLive

  defp appliance_component(%{type: :switch_slider}),
    do: ArgusWeb.ApplianceSwitchSliderLive

  def render(assigns) do
    ~H"""
    <.dashboard
      title={@space.name}
      section="Appliances"
      count={length(@space.appliances)}
      crumbs={[{"Homes", ~p"/homes"}, {@home.name, ~p"/homes/#{@home.slug}"}]}
      add="Add appliance"
      event="show_add_form"
      settings="Space settings"
    >
      <.live_component
        :for={appliance <- @space.appliances}
        module={appliance_component(appliance)}
        id={appliance.slug}
        appliance={appliance}
      />
      <:empty :if={@space.appliances == []}>No appliances in this space yet.</:empty>
      <:dialog>
        <.live_component
          :if={@show_add_form}
          module={ArgusWeb.ApplianceFormComponent}
          id="appliance-form"
          parent={@space}
        />
        <.live_component
          :if={@show_settings}
          module={ArgusWeb.ManageSpaceFormComponent}
          id="settings"
          home_slug={@home.slug}
          parent={@space}
        />
      </:dialog>
    </.dashboard>
    """
  end
end
