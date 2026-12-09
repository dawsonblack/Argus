defmodule ArgusWeb.ApplianceFormComponent do
  use ArgusWeb, :live_component

  alias Argus.Homes
  alias Argus.Homes.Appliance

  def update(assigns, socket) do
  changeset = Homes.appliance_changeset(%Appliance{})
  {:ok, assign(socket, assigns)
    |> assign(:changeset, changeset)}
end


  def handle_event("save", %{"appliance" => appliance_params}, socket) do
    case Homes.create_appliance(socket.assigns.parent, appliance_params) do
      {:ok, _appliance} ->
        send(self(), :appliance_created)
        {:noreply, assign(socket, changeset: Homes.appliance_changeset(%Appliance{}))}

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
        <h2 id="form-title" class="form-title">New appliance</h2>
        <p class="form-help">Register an appliance. Device commands and worker setup are managed separately.</p>
        <.form for={@form} phx-submit="save" phx-target={@myself}>
          <.input field={@form[:name]} type="text" label="Name" />
          <.input field={@form[:mac_address]} type="text" label="MAC address" />
          <.input field={@form[:protocol]} type="select" label="Communication protocol" options={[{"Bluetooth", "bluetooth"}, {"Zigbee", "zigbee"}]} prompt="Choose a protocol" />
          <.input field={@form[:type]} type="select" label="Control type" options={[{"Power switch", "switch"}, {"Power and volume", "switch_slider"}]} />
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
