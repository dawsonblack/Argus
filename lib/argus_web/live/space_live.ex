defmodule ArgusWeb.SpaceLive do
  use ArgusWeb, :live_view
  require Logger
  import ArgusWeb.StewardComponents
  alias Argus.Homes
  alias Argus.DeviceCommunication.CommandPipeline
  def mount(%{"home_slug" => home_slug, "space_slug" => space_slug}, _session, socket) do
    home = Homes.get_home_by_slug(home_slug)
    space = if home, do: load_space(home, space_slug)

    if space do
      mount_space(socket, home, space)
    else
      {:ok, socket |> put_flash(:error, "Space not found.") |> push_navigate(to: ~p"/homes")}
    end
  end

  defp load_space(home, slug), do: Homes.get_space_by_slug(home, slug) |> Argus.Repo.preload(appliances: :appliance_commands)

  defp mount_space(socket, home, space) do

    if connected?(socket) do
      Enum.each(space.appliances, fn appliance ->
        Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(appliance.mac_address))

        Enum.each(Homes.list_commands_of_type_in_appliance(appliance, "read"), fn command ->
          CommandPipeline.read_payload(appliance, command.name) |> CommandPipeline.send_command_to_device()
        end)
      end)
    end

    {:ok,
      socket
      |> assign(home_slug: home.slug, home: home)
      |> assign(space: space)
      |> assign(space_slug: space.slug, page_title: space.name)
      |> assign(:show_add_form, false)
      |> assign(:show_settings, false)}
  end

  def handle_event("show_add_form", _params, socket) do
    {:noreply, assign(socket, show_add_form: true, show_settings: false)}
  end

  def handle_event("show_settings", _params, socket) do
    {:noreply, assign(socket, show_settings: true, show_add_form: false)}
  end

  def handle_info(:appliance_created, socket) do
    space = load_space(socket.assigns.home, socket.assigns.space_slug)
    old_ids = MapSet.new(socket.assigns.space.appliances, & &1.id)
    if connected?(socket) do
      for appliance <- space.appliances, not MapSet.member?(old_ids, appliance.id) do
        Phoenix.PubSub.subscribe(Argus.PubSub, CommandPipeline.appliance_topic(appliance.mac_address))
      end
    end
    {:noreply, assign(socket, space: space, show_add_form: false)}
  end

  def handle_info(:settings_closed, socket) do
    {:noreply, assign(socket, show_settings: false)}
  end


  def handle_info(:form_canceled, socket) do
    {:noreply, assign(socket, show_add_form: false)}
  end

  def handle_info({:state_update, %{"mac_address" => mac} = state}, socket) do
    case Enum.find(socket.assigns.space.appliances, fn appliance ->
      String.downcase(appliance.mac_address) == String.downcase(mac)
    end) do
      nil -> :ok
      appliance -> send_update(appliance_component(appliance), id: appliance.slug, state_update: state)
    end

    {:noreply, socket}
  end

  def handle_info({:send_command, _payload}, socket), do: {:noreply, socket}

  def handle_info({:connection, _connection}, socket), do: {:noreply, socket}

  def handle_info({:error, _message}, socket), do: {:noreply, socket}

  def handle_info(msg, socket) do
    Logger.warning("SpaceLive: unexpected message: #{inspect(msg)}")
    {:noreply, socket}
  end

  defp appliance_component(%{type: :switch}), do: ArgusWeb.ApplianceSwitchLive

  defp appliance_component(%{type: :switch_slider}),
    do: ArgusWeb.ApplianceSwitchSliderLive

  def render(assigns) do
    ~H"""
    <.shell active={:homes}>
      <div class="page-container">
        <div class="breadcrumb"><.link navigate={~p"/homes"}>Homes</.link><.glyph name="chevron"/><.link navigate={~p"/homes/#{@home_slug}"}>{@home.name}</.link><.glyph name="chevron"/><span>{@space.name}</span></div>
        <section class="hero hero-space">
          <div class="hero-copy"><p class="eyebrow">Your space</p><h1>{@space.name}</h1><p>{count_label(length(@space.appliances), "appliance")} registered in this space</p></div>
          <.architecture kind={space_icon(@space.name)}/>
          <button type="button" class="button secondary hero-settings" phx-click="show_settings"><.glyph name="settings"/> Manage space</button>
        </section>
        <div class="section-heading">
          <div><p class="eyebrow">Direct control</p><h2>Appliances <span class="count">{length(@space.appliances)}</span></h2></div>
          <button class="button primary" type="button" phx-click="show_add_form"><.glyph name="plus"/> Add appliance</button>
        </div>
        <div class="appliance-grid">
          <.live_component :for={appliance <- @space.appliances} module={appliance_component(appliance)} id={appliance.slug} appliance={appliance}/>
          <button :if={@space.appliances == []} type="button" class="empty-card" phx-click="show_add_form"><.glyph name="plus"/><strong>Add an appliance</strong><span>Connect a device to this space.</span></button>
        </div>
        <div class="quiet-panel"><.mark/><div><h3>Prefer to ask?</h3><p>Open the household conversation with Argus.</p></div><.link navigate={~p"/chat"} class="button secondary">Conversation <.glyph name="arrow"/></.link></div>
      </div>
      <.live_component :if={@show_add_form} module={ArgusWeb.ApplianceFormComponent} id="appliance-form" parent={@space}/>
      <.live_component :if={@show_settings} module={ArgusWeb.ManageSpaceFormComponent} id="settings" home_slug={@home_slug} parent={@space}/>
    </.shell>
    """
  end
end
