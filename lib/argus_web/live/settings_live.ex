defmodule ArgusWeb.SettingsLive do
  use ArgusWeb, :live_view
  import ArgusWeb.StewardComponents
  alias Argus.Assistant.LLM
  alias Argus.Settings

  def mount(_params, _session, socket) do
    settings = Settings.get()

    {models, model_list_status} =
      if connected?(socket) do
        case LLM.list_models() do
          {:ok, models} -> {models, :ready}
          {:error, _} -> {[], :unavailable}
        end
      else
        {[], :loading}
      end

    {:ok,
     assign(socket,
       settings: settings,
       models: models,
       model_list_status: model_list_status,
       form: to_form(Settings.changeset(settings)),
       saved: false,
       page_title: "Settings"
     )}
  end

  def handle_event("validate", %{"settings" => params}, socket) do
    changeset = Settings.changeset(socket.assigns.settings, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate), saved: false)}
  end

  def handle_event("save", %{"settings" => params}, socket) do
    case Settings.update(params) do
      {:ok, settings} ->
        {:noreply,
         assign(socket,
           settings: settings,
           form: to_form(Settings.changeset(settings)),
           saved: true
         )}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset), saved: false)}
    end
  end

  def render(assigns) do
    ~H"""
    <.shell active={:settings}>
      <div class="page-container settings-page">
        <header class="settings-header">
          <h1>Settings</h1>
        </header>

        <.form for={@form} id="argus-settings" phx-change="validate" phx-submit="save">
          <section class="settings-panel" aria-labelledby="assistant-settings-heading">
            <h2 id="assistant-settings-heading">Assistant</h2>
            <div class="settings-grid">
              <.number_field field={@form[:max_rounds]} label="Maximum response rounds"
                help="Maximum times Argus can prompt himself during a response, for more advanced requests."/>
              <.number_field field={@form[:history_limit]} label="Past messages"
                help="How much of the conversation history Argus can see at once."/>
              <div class="settings-field">
                <label for={@form[:thinking].id}>Thinking</label>
                <select id={@form[:thinking].id} name={@form[:thinking].name}
                  aria-describedby="thinking-help">
                  <option value="false" selected={to_string(@form[:thinking].value) == "false"}>Off</option>
                  <option value="true" selected={to_string(@form[:thinking].value) == "true"}>On</option>
                </select>
                <p class="settings-help" id="thinking-help">Enable reasoning for models that support it. May increase response time.</p>
                <p :for={error <- @form[:thinking].errors} class="settings-error">{translate_error(error)}</p>
              </div>
            </div>
          </section>

          <section class="settings-panel settings-panel--advanced" aria-labelledby="advanced-settings-heading"
            aria-describedby="advanced-settings-warning">
            <h2 id="advanced-settings-heading">Advanced settings</h2>
            <p class="settings-warning" id="advanced-settings-warning">
              Change these only if you understand your model and device configuration.
              Incorrect values can cause excessive memory use, long waits, or failed requests.
            </p>
            <div class="settings-grid">
              <div class="settings-field">
                <label for={@form[:ollama_model].id}>Ollama model</label>
                <select id={@form[:ollama_model].id} name={@form[:ollama_model].name}
                  required aria-describedby="model-help">
                  <option :if={@settings.ollama_model not in @models} value={@settings.ollama_model}
                    selected={@form[:ollama_model].value == @settings.ollama_model}>
                    {@settings.ollama_model} (current)
                  </option>
                  <option :for={model <- @models} value={model}
                    selected={@form[:ollama_model].value == model}>{model}</option>
                </select>
                <p class="settings-help" id="model-help">
                  <%= cond do %>
                    <% @model_list_status == :loading -> %>
                      Loading installed Ollama models…
                    <% @model_list_status == :unavailable -> %>
                      Could not load Ollama models. Your current model is retained.
                    <% @models == [] -> %>
                      No installed Ollama models found. Your current model is retained.
                    <% @settings.ollama_model not in @models -> %>
                      Your current model is not installed. Choose an available model to change it.
                    <% true -> %>
                      Choose an installed Ollama model.
                  <% end %>
                </p>
                <p :for={error <- @form[:ollama_model].errors} class="settings-error">{translate_error(error)}</p>
              </div>
              <.number_field field={@form[:ollama_context_window]} label="Context window (tokens)"
                help="Total model context. Larger values require more memory."/>
              <.number_field field={@form[:ollama_connect_timeout_ms]} label="Connection timeout (ms)"
                help="Maximum time to connect to Ollama."/>
              <.number_field field={@form[:ollama_response_timeout_ms]} label="Response timeout (ms)"
                help="Maximum receive timeout for a model call."/>
              <.number_field field={@form[:device_timeout_ms]} label="Device response timeout (ms)"
                help="How long the assistant waits for a synchronous device read or write acknowledgment."/>
            </div>
          </section>

          <div class="settings-actions">
            <p :if={@saved} class="settings-saved" role="status">Settings saved.</p>
            <p :if={@form.errors != []} class="settings-error" role="status">Check the highlighted settings.</p>
            <button type="submit" class="button primary">Save settings</button>
          </div>
        </.form>
      </div>
    </.shell>
    """
  end

  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true
  attr :help, :string, required: true

  defp number_field(assigns) do
    range = Settings.range(assigns.field.field)
    assigns = assign(assigns, min: range.first, max: range.last)

    ~H"""
    <div class="settings-field">
      <label for={@field.id}>{@label}</label>
      <input type="number" id={@field.id} name={@field.name} value={@field.value}
        min={@min} max={@max} step="1" required phx-debounce="blur"
        aria-invalid={if @field.errors != [], do: "true", else: "false"}
        aria-describedby={"#{@field.id}-help"}/>
      <p class="settings-help" id={"#{@field.id}-help"}>{@help}</p>
      <p :for={error <- @field.errors} class="settings-error">{translate_error(error)}</p>
    </div>
    """
  end
end
