defmodule ArgusWeb.HomeLive do
  use ArgusWeb, :live_view
  import ArgusWeb.UIComponents
  alias Argus.Homes

  def mount(%{"slug" => slug}, _session, socket) do
    home =
      Homes.get_home_by_slug(slug)
      |> Argus.Repo.preload(:spaces)

    {:ok,
     socket
     |> assign(home: home)
     |> assign(slug: slug)
     |> assign(:show_add_form, false)
     |> assign(:show_settings, false)}
  end

  def handle_event("show_add_form", _params, socket) do
    {:noreply, assign(socket, show_add_form: true, show_settings: false)}
  end

  def handle_event("show_settings", _params, socket) do
    {:noreply, assign(socket, show_settings: true, show_add_form: false)}
  end

  def handle_info(:space_created, socket) do
    home =
      Homes.get_home_by_slug(socket.assigns.slug)
      |> Argus.Repo.preload(:spaces)

    {:noreply, assign(socket, home: home, show_add_form: false)}
  end

  def handle_info(:settings_closed, socket) do
    {:noreply, assign(socket, show_settings: false)}
  end

  def handle_info(:form_canceled, socket) do
    {:noreply, assign(socket, show_add_form: false)}
  end

  def render(assigns) do
    ~H"""
    <.dashboard
      title={@home.name}
      section="Spaces"
      count={length(@home.spaces)}
      detail={@home.address}
      crumbs={[{"Homes", ~p"/homes"}]}
      add="Add space"
      event="show_add_form"
      settings="Home settings"
    >
      <.directory_card
        :for={space <- @home.spaces}
        title={space.name}
        mark="▦"
        navigate={~p"/homes/#{@home.slug}/#{space.slug}"}
      />
      <:empty :if={@home.spaces == []}>
        No spaces yet. Add a room or area to organize your appliances.
      </:empty>
      <:dialog>
        <.live_component
          :if={@show_add_form}
          module={ArgusWeb.AddSpaceFormComponent}
          id="space-form"
          home={@home}
        />
        <.live_component
          :if={@show_settings}
          module={ArgusWeb.ManageHomeFormComponent}
          id="settings"
          home={@home}
        />
      </:dialog>
    </.dashboard>
    """
  end
end
