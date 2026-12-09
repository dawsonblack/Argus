defmodule ArgusWeb.HomeLive do
  use ArgusWeb, :live_view
  import ArgusWeb.StewardComponents
  alias Argus.Homes
  alias Argus.Repo

  def mount(%{"slug" => slug}, _session, socket) do
    case load_home(slug) do
      nil -> {:ok, socket |> put_flash(:error, "Home not found.") |> push_navigate(to: ~p"/homes")}
      home -> {:ok, assign(socket, home: home, slug: slug, show_add_form: false, show_settings: false, page_title: home.name)}
    end
  end

  defp load_home(slug), do: Homes.get_home_by_slug(slug) |> Repo.preload(spaces: :appliances)

  def handle_event("show_add_form", _params, socket),
    do: {:noreply, assign(socket, show_add_form: true, show_settings: false)}

  def handle_event("show_settings", _params, socket),
    do: {:noreply, assign(socket, show_settings: true, show_add_form: false)}

  def handle_info(:space_created, socket),
    do: {:noreply, assign(socket, home: load_home(socket.assigns.slug), show_add_form: false)}

  def handle_info(:settings_closed, socket), do: {:noreply, assign(socket, show_settings: false)}
  def handle_info(:form_canceled, socket), do: {:noreply, assign(socket, show_add_form: false)}

  def render(assigns) do
    ~H"""
    <.shell active={:homes}>
      <div class="page-container">
        <div class="breadcrumb"><.link navigate={~p"/homes"}>Homes</.link><.glyph name="chevron"/><span>{@home.name}</span></div>
        <section class="hero hero-home">
          <div class="hero-copy">
            <p class="eyebrow">Your residence</p><h1>{@home.name}</h1>
            <p>Your spaces, together.</p>
            <div class="hero-metrics">
              <span><strong>{length(@home.spaces)}</strong> Spaces</span>
              <span><strong>{Enum.sum(Enum.map(@home.spaces, &length(&1.appliances)))}</strong> Appliances in spaces</span>
            </div>
          </div>
          <.architecture kind="home" />
          <button type="button" class="button secondary hero-settings" phx-click="show_settings"><.glyph name="settings"/> Manage home</button>
        </section>
        <div class="section-heading">
          <div><p class="eyebrow">Inside your home</p><h2>Spaces <span class="count">{length(@home.spaces)}</span></h2></div>
          <button class="button primary" type="button" phx-click="show_add_form"><.glyph name="plus"/> Add space</button>
        </div>
        <div class="space-grid">
          <.link :for={space <- @home.spaces} navigate={~p"/homes/#{@home.slug}/#{space.slug}"} class="residence-card space-card">
            <.architecture kind={space_icon(space.name)} />
            <div class="residence-body"><h3>{space.name}</h3><p>{count_label(length(space.appliances), "appliance")}</p><span class="card-entry">Enter space <.glyph name="arrow"/></span></div>
          </.link>
          <button :if={@home.spaces == []} type="button" class="empty-card" phx-click="show_add_form"><.glyph name="plus"/><strong>Create a space</strong><span>Rooms, outdoor areas, or any part of your home.</span></button>
        </div>
        <div class="quiet-panel"><.mark/><div><h3>Need something?</h3><p>Speak naturally with Argus in your shared conversation.</p></div><.link navigate={~p"/chat"} class="button secondary">Conversation <.glyph name="arrow"/></.link></div>
      </div>
      <.live_component :if={@show_add_form} module={ArgusWeb.AddSpaceFormComponent} id="space-form" home={@home}/>
      <.live_component :if={@show_settings} module={ArgusWeb.ManageHomeFormComponent} id="settings" home={@home}/>
    </.shell>
    """
  end
end
