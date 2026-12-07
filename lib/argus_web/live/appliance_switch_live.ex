defmodule ArgusWeb.ApplianceSwitchLive do
  use Phoenix.LiveComponent

  alias ArgusWeb.ApplianceControls

  defdelegate update(assigns, socket), to: ApplianceControls
  defdelegate handle_event(event, params, socket), to: ApplianceControls

  def render(assigns) do
    ~H"""
    <article
      id={"appliance-#{@appliance.slug}"}
      class={["dashboard-card dashboard-device", @power == "on" && "is-on"]}
    >
      <ApplianceControls.power_controls appliance={@appliance} power={@power} myself={@myself} />
    </article>
    """
  end
end
