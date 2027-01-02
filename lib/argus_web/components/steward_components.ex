defmodule ArgusWeb.StewardComponents do
  @moduledoc "The shared, local-first Argus interface."
  use ArgusWeb, :html

  attr :name, :string, required: true
  attr :class, :string, default: ""
  def glyph(assigns) do
    ~H"""
    <svg class={["argus-icon", @class]} viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <use href={"/images/argus-icons.svg##{@name}"} />
    </svg>
    """
  end

  def mark(assigns) do
    ~H"""
    <svg class="argus-mark" viewBox="0 0 40 40" fill="none" aria-hidden="true">
      <path d="M6 33V17L20 5l14 12v16" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/>
      <path d="M12 28q8 9 16 0" stroke="var(--gold)" stroke-width="1.8" stroke-linecap="round"/>
      <circle cx="20" cy="22" r="3.2" fill="var(--gold)"/>
    </svg>
    """
  end

  attr :active, :atom, default: :homes
  slot :inner_block, required: true
  def shell(assigns) do
    ~H"""
    <div class="argus-shell">
      <a class="skip-link" href="#argus-content">Skip to content</a>
      <aside class="argus-sidebar">
        <.link navigate={~p"/homes"} class="argus-brand" aria-label="Argus home">
          <.mark />
          <span>ARGUS</span>
        </.link>
        <div class="sidebar-divider"></div>
        <span class="nav-label">Residence</span>
        <nav aria-label="Main navigation" class="argus-nav">
          <.link navigate={~p"/homes"} aria-label="Homes" class={["nav-item", @active == :homes && "selected"]} aria-current={if @active == :homes, do: "page"}>
            <.glyph name="home" /><span>Homes</span>
          </.link>
          <.link navigate={~p"/chat"} aria-label="Conversation" class={["nav-item", @active == :chat && "selected"]} aria-current={if @active == :chat, do: "page"}>
            <.glyph name="conversation" /><span>Conversation</span>
          </.link>
          <.link navigate={~p"/settings"} aria-label="Settings" class={["nav-item", @active == :settings && "selected"]} aria-current={if @active == :settings, do: "page"}>
            <.glyph name="settings" /><span>Settings</span>
          </.link>
        </nav>
        <div class="sidebar-foot">
          <span class="presence-dot" aria-hidden="true"></span>
          <div><strong>Argus</strong><small>Local-first intelligence</small></div>
        </div>
      </aside>
      <main id="argus-content" class="argus-main" tabindex="-1">
        {render_slot(@inner_block)}
      </main>
    </div>
    """
  end

  attr :kind, :string, default: "home"
  def architecture(assigns) do
    ~H"""
    <div class={ ["architecture", "art-#{@kind}"] } aria-hidden="true">
      <svg class="architecture-grid" viewBox="0 0 360 150" preserveAspectRatio="xMidYMid slice" fill="none">
        <path d="M0 120H360M0 90H360M0 60H360M0 30H360M60 0V150M120 0V150M180 0V150M240 0V150M300 0V150" stroke="currentColor" stroke-width=".5" opacity=".12"/>
        <circle cx="180" cy="75" r="56" stroke="currentColor" opacity=".18" stroke-dasharray="2 5"/>
        <circle cx="180" cy="75" r="43" stroke="currentColor" opacity=".12"/>
        <path d="M0 150L180 75L360 150M0 0L180 75L360 0" stroke="currentColor" opacity=".08"/>
        <g :if={@kind == "home"} stroke="currentColor" stroke-width=".8" stroke-linejoin="round">
          <path d="M88 96L88 57L157 24L226 57V96L157 129Z" fill="#bfa078" fill-opacity=".05"/>
          <path d="M157 24L250 42L274 69L226 57M226 57L274 69V108L226 96M157 129L226 96L274 108M88 57L157 89L226 57M157 89V129"/>
          <path d="M102 64L140 82V109L102 91ZM172 91L209 73V100L172 118ZM239 69L260 76V100L239 94Z" fill="#c9a779" fill-opacity=".22"/>
          <path d="M121 73V100M190 82V109M250 73V97" opacity=".65"/>
        </g>
      </svg>
      <.glyph :if={@kind != "home"} name={@kind} class="architecture-symbol" />
      <span class="art-corner corner-a"></span><span class="art-corner corner-b"></span>
    </div>
    """
  end

  def space_icon(name) do
    name = (name || "") |> String.downcase() |> String.replace(~r/[-_]+/, " ")

    cond do
      String.contains?(name, ["wine cellar", "wine room", "bar", "speakeasy"]) -> "wine-cellar"
      Regex.match?(~r/\b(?:theater|theatre|media|movies?|tv)\b/, name) -> "theater"
      String.contains?(name, ["library", "reading", "study"]) -> "library"
      Regex.match?(~r/\b(?:foyer|entry(?:way)?|entrance|mud ?room)\b/, name) -> "foyer"
      String.contains?(name, "laundry") -> "laundry"
      String.contains?(name, "dining") -> "dining"
      String.contains?(name, "kitchen") -> "kitchen"
      String.contains?(name, ["living", "family", "lounge"]) -> "sofa"
      String.contains?(name, "bath") -> "water"
      String.contains?(name, "office") -> "desk"
      String.contains?(name, ["gym", "fitness"]) -> "gym"
      String.contains?(name, ["garden", "yard", "patio", "deck"]) -> "leaf"
      String.contains?(name, "garage") -> "garage"
      String.contains?(name, ["bed", "guest"]) -> "bed"
      true -> "space"
    end
  end

  attr :appliance, :map, required: true
  def appliance_glyph(assigns) do
    icon = appliance_icon(assigns.appliance)
    assigns = assign(assigns, icon: icon, stateful?: icon not in ["slider", "appliance"])

    ~H"""
    <div class="device-icon" data-icon={@icon}>
      <.glyph name={if @icon == "audio", do: "audio-idle", else: @icon} class={if @stateful?, do: "device-icon-idle", else: ""}/>
      <.glyph :if={@stateful?} name={"#{@icon}-active"} class="device-icon-active"/>
    </div>
    """
  end

  def appliance_icon(appliance) do
    name = (appliance.name || "") |> String.downcase() |> String.replace(~r/[-_]+/, " ")

    cond do
      String.contains?(name, ["light", "lamp", "chandelier", "sconce", "lantern"]) ->
        "light"

      Regex.match?(
        ~r/\b(?:speakers?|loudspeakers?|horns?|stereos?|audio|noise|sound|soundbars?|subwoofers?|amplifiers?|buzzers?|sirens?)\b/,
        name
      ) ->
        "audio"

      Regex.match?(~r/\b(?:fans?|ventilators?|blowers?|range hoods?|extractors?|bed ?jets?)\b/, name) ->
        "fan"

      Regex.match?(~r/\b(?:(?:smart ?|door ?)?(?:un)?lock(?:s|ed|ing)?|dead ?bolts?)\b/, name) ->
        "lock"

      Regex.match?(~r/\b(?:doors?|doorways?|gates?|garage openers?)\b/, name) ->
        "door"

      true ->
        fallback_appliance_icon(appliance)
    end
  end

  defp fallback_appliance_icon(appliance) do
    cells = Map.get(appliance, :appliance_cells, [])

    direct_controls? =
      Enum.any?(Map.get(appliance, :appliance_commands, []), fn command ->
        is_nil(command.appliance_cell_id) and command.command_type in ["read", "write"]
      end)

    cond do
      Enum.any?(cells, &power_switch?/1) -> "power"
      direct_controls? -> "appliance"
      match?([%{type: "switch"}], cells) -> "switch"
      match?([%{type: "slider"}], cells) -> "slider"
      true -> "appliance"
    end
  end

  defp power_switch?(%{type: "switch", appliance_commands: commands}) do
    Enum.any?(commands, fn command ->
      command.role == "activation_state" and String.downcase(command.name) == "power"
    end)
  end

  defp power_switch?(_), do: false

  def count_label(count, noun), do: "#{count} #{noun}#{if count == 1, do: "", else: "s"}"
end
