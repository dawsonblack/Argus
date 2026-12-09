defmodule ArgusWeb.HomesListLive do
  use ArgusWeb, :live_view
  import ArgusWeb.StewardComponents
  alias Argus.Homes
  alias Argus.Repo

  def mount(_params, _session, socket) do
    {:ok, assign(socket, homes: load_homes(), show_home_form: false, page_title: "Homes")}
  end

  defp load_homes, do: Homes.list_homes() |> Repo.preload(:spaces)

  def handle_event("show_home_form", _params, socket),
    do: {:noreply, assign(socket, show_home_form: true)}

  def handle_info(:home_created, socket),
    do: {:noreply, assign(socket, homes: load_homes(), show_home_form: false)}

  def handle_info(:form_canceled, socket),
    do: {:noreply, assign(socket, show_home_form: false)}

  def render(assigns) do
    ~H"""
    <.shell active={:homes}>
      <div class="page-container">
        <div class="breadcrumb"><span>Residence</span><.glyph name="chevron"/><span>Homes</span></div>
        <section class="hero hero-homes">
          <div class="hero-copy">
            <p class="eyebrow">Your home, alive.</p>
            <h1>Welcome home.</h1>
            <p>One intelligence, devoted to the places you call home.</p>
          </div>
          <.architecture kind="home" />
        </section>
        <div class="section-heading">
          <div><p class="eyebrow">Residence</p><h2>Your homes <span class="count">{length(@homes)}</span></h2></div>
          <button type="button" class="button primary" phx-click="show_home_form"><.glyph name="plus"/> Add home</button>
        </div>
        <div id="home-list" class="residence-grid">
          <.link :for={home <- @homes} navigate={~p"/homes/#{home.slug}"} class="residence-card">
            <.architecture kind="home" />
            <div class="residence-body">
              <span class="eyebrow">Home</span>
              <h3>{home.name}</h3>
              <p>{count_label(length(home.spaces), "space")}</p>
              <span class="card-entry">Enter home <.glyph name="arrow"/></span>
            </div>
          </.link>
          <button :if={@homes == []} type="button" class="empty-card" phx-click="show_home_form">
            <.glyph name="plus"/><strong>Add your first home</strong><span>Begin by creating a place for Argus.</span>
          </button>
        </div>
        <footer class="page-foot">Welcome to the future. It's simple.</footer>
      </div>
      <.live_component :if={@show_home_form} module={ArgusWeb.AddHomeFormComponent} id="home-form" />
    </.shell>
    """
  end
end
