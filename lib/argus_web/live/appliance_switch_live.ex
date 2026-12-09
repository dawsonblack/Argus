defmodule ArgusWeb.ApplianceSwitchLive do
  use Phoenix.LiveComponent
  alias ArgusWeb.ApplianceControls

  defdelegate update(assigns, socket), to: ApplianceControls
  defdelegate handle_event(event, params, socket), to: ApplianceControls

  def render(assigns) do
    assigns =
      assign(assigns,
        power: Map.get(assigns.reported, "power"),
        requested_power: Map.get(assigns.requested, "power")
      )
    ~H"""
    <article id={"appliance-#{@appliance.slug}"} class={["appliance-card", @power == "on" && "appliance-on"]}>
      <ApplianceControls.power_controls appliance={@appliance} power={@power} requested_power={@requested_power} myself={@myself}/>
    </article>
    """
  end
end
