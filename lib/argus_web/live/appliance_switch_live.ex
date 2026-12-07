defmodule ArgusWeb.ApplianceSwitchLive do
  use Phoenix.LiveComponent

  alias ArgusWeb.ApplianceControls

  defdelegate update(assigns, socket), to: ApplianceControls
  defdelegate handle_event(event, params, socket), to: ApplianceControls

  def render(assigns) do
    ~H"""
    <div
      id={"appliance-#{@appliance.slug}"}
      class={"item-card appliance #{if @power == "on", do: "on", else: ""}"}
    >
      <ApplianceControls.power_controls appliance={@appliance} power={@power} myself={@myself} />
    </div>
    """
  end
end
