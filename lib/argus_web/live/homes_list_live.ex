defmodule ArgusWeb.HomesListLive do
  use ArgusWeb, :live_view
  import ArgusWeb.UIComponents
  alias Argus.Homes

  def mount(_params, _session, socket) do
    homes = Homes.list_homes()

    {:ok,
     socket
     |> assign(homes: homes)
     |> assign(:show_home_form, false)}
  end

  def handle_event("show_home_form", _params, socket) do
    {:noreply, assign(socket, show_home_form: true)}
  end

  def handle_info(:home_created, socket) do
    # Refetch homes or append it
    {:noreply, assign(socket, homes: Homes.list_homes(), show_home_form: false)}
  end

  def handle_info(:form_canceled, socket) do
    {:noreply, assign(socket, show_home_form: false)}
  end

  def render(assigns) do
    ~H"""
    <.dashboard
      title="Homes"
      section="Homes"
      count={length(@homes)}
      add="Add home"
      event="show_home_form"
    >
      <.directory_card
        :for={home <- @homes}
        title={home.name}
        detail={home.address}
        mark="⌂"
        navigate={~p"/homes/#{home.slug}"}
      />
      <:empty :if={@homes == []}>No homes yet. Add a home to start organizing your spaces.</:empty>
      <:dialog>
        <.live_component :if={@show_home_form} module={ArgusWeb.AddHomeFormComponent} id="home-form" />
      </:dialog>
    </.dashboard>
    """
  end
end
