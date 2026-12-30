defmodule ArgusWeb.UIComponents do
  use Phoenix.Component

  attr :myself, :any, required: true
  attr :name, :string, required: true

  def delete_confirmation(assigns) do
    ~H"""
    <div class="item-form" role="alertdialog" aria-modal="true" aria-labelledby="delete-title">
      <h2 id="delete-title">Delete {@name}?</h2>
      <p class="form-help">This cannot be undone.</p>
      <div class="form-actions">
        <button type="button" phx-click="delete_canceled" phx-target={@myself} class="cancel">Cancel</button>
        <button type="button" phx-click="delete" phx-target={@myself} id="delete" class="save">Delete</button>
      </div>
    </div>
    """
  end
end
