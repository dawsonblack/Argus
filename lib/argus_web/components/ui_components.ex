defmodule ArgusWeb.UIComponents do
  use Phoenix.Component
  attr :title, :string, required: true
  attr :section, :string, required: true
  attr :count, :integer, required: true
  attr :add, :string, required: true
  attr :event, :string, required: true
  attr :detail, :string, default: nil
  attr :crumbs, :list, default: []
  attr :settings, :string, default: nil
  slot :inner_block, required: true
  slot :empty
  slot :dialog

  def dashboard(assigns) do
    ~H"""
    <div class="home-dashboard">
      <div class="dashboard-masthead">
        <div class="dashboard-width">
          <.link navigate="/homes" class="dashboard-brand">
            <span aria-hidden="true">◈</span> Argus
          </.link>
        </div>
      </div>
      <div class="dashboard-width dashboard-content">
        <nav :if={@crumbs != []} class="dashboard-trail" aria-label="Breadcrumb">
          <ol>
            <li :for={{label, path} <- @crumbs}>
              <.link navigate={path}>{label}</.link><span aria-hidden="true">/</span>
            </li>
            <li aria-current="page">{@title}</li>
          </ol>
        </nav>
        <div class="dashboard-heading">
          <div>
            <h1>{@title}</h1>
            <p :if={@detail}>{@detail}</p>
          </div>
          <button :if={@settings} type="button" class="dashboard-secondary" phx-click="show_settings">
            {@settings}
          </button>
        </div>
        <section aria-label={@section}>
          <div class="dashboard-toolbar">
            <h2>{@section} <span>{@count}</span></h2>
            <button type="button" class="dashboard-primary" phx-click={@event}>
              <span aria-hidden="true">+</span> {@add}
            </button>
          </div>
          <div :if={@count > 0} class="dashboard-grid">{render_slot(@inner_block)}</div>
          <div :if={@count == 0} class="dashboard-empty">{render_slot(@empty)}</div>
        </section>
      </div>
      {render_slot(@dialog)}
    </div>
    """
  end

  attr :title, :string, required: true
  attr :navigate, :string, required: true
  attr :mark, :string, required: true
  attr :detail, :string, default: nil

  def directory_card(assigns) do
    ~H"""
    <.link navigate={@navigate} class="dashboard-card dashboard-directory">
      <span class="dashboard-mark" aria-hidden="true">{@mark}</span>
      <span class="dashboard-arrow" aria-hidden="true">↗</span>
      <h3>{@title}</h3>
      <p :if={@detail}>{@detail}</p>
    </.link>
    """
  end

  def delete_confirmation(assigns) do
    ~H"""
    <div class="item-form">
      <p>Are you sure you want to delete? "{@name}" will be deleted forever</p>
      <div class="form-actions">
        <button phx-click="delete_canceled" phx-target={@myself} class="cancel">Cancel</button>
        <button phx-click="delete" phx-target={@myself} id="delete" class="save">Delete</button>
      </div>

      <style>
        #delete {
          background-color: #dc2626;
          color: #f9fafb;
        }

        #delete:hover {
          background-color: #b91c1c;
        }
      </style>
    </div>
    """
  end
end
