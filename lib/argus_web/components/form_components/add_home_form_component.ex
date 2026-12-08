defmodule ArgusWeb.AddHomeFormComponent do
  use ArgusWeb, :live_component

  alias Argus.Homes
  alias Argus.Homes.Home

  def update(_assigns, socket) do
    changeset = Homes.home_changeset(%Home{})
    {:ok, assign(socket, changeset: changeset)}
  end

  def handle_event("save", %{"home" => home_params}, socket) do
    case Homes.create_home(home_params) do
      {:ok, _home} ->
        send(self(), :home_created)
        {:noreply, assign(socket, changeset: Homes.home_changeset(%Home{}))}

      {:error, changeset} ->
        {:noreply, assign(socket, changeset: changeset)}
    end
  end

  def handle_event("cancel", _params, socket) do
    send(self(), :form_canceled)
    {:noreply, socket}
  end

  def render(assigns) do
    assigns = assign(assigns, form: to_form(assigns.changeset))
    ~H"""
    <div class="item-form-backdrop">
      <div class="item-form" role="dialog" aria-modal="true" aria-labelledby="form-title">
        <h2 id="form-title" class="form-title">New home</h2>
        <p class="form-help">Give your home a name and an address.</p>
        <.form for={@form} phx-submit="save" phx-target={@myself}>
          <.input field={@form[:name]} type="text" label="Name" />
          <.input field={@form[:address]} type="text" label="Address" />
          <div class="form-actions">
            <button type="button" phx-click="cancel" phx-target={@myself} class="cancel">Cancel</button>
            <button type="submit" class="save">Save</button>
          </div>
        </.form>
      </div>
    </div>
    """
  end
end
