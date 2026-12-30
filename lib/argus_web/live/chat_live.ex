defmodule ArgusWeb.ChatLive do
  use ArgusWeb, :live_view
  import ArgusWeb.StewardComponents
  alias Argus.Chat
  alias Argus.Chat.Message

  @topic "chat:global"

  def mount(_params, _session, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Argus.PubSub, @topic)
    {:ok, assign(socket, messages: Chat.list_messages(), input: "", typing: false,
      error: nil, query: "", modality: "all", sender: "all", page_title: "Conversation")}
  end

  def handle_event("send", %{"text" => text}, socket) do
    if String.trim(text) == "" do
      {:noreply, socket}
    else
      # Existing identity behavior; authenticated inhabitants are a separate feature.
      message = %{sender: "Dawson", modality: "typed", text: text}
      case Chat.create_message(message) do
        {:ok, _message} ->
          Phoenix.PubSub.broadcast_from(Argus.PubSub, self(), @topic, {:user_message, message})
          {:noreply, socket |> assign(messages: Chat.list_messages(), input: "", error: nil) |> push_event("argus:sent", %{text: text})}
        {:error, _changeset} ->
          {:noreply, assign(socket, input: text, error: "Your message could not be saved. Please try again.")}
      end
    end
  end

  def handle_event("filter", params, socket) do
    {:noreply, assign(socket, query: Map.get(params, "query", ""), modality: Map.get(params, "modality", "all"), sender: Map.get(params, "sender", "all"))}
  end

  def handle_info({:user_message, _message}, socket), do: {:noreply, assign(socket, messages: Chat.list_messages())}
  def handle_info({:assistant_status, :typing}, socket), do: {:noreply, assign(socket, typing: true, error: nil)}
  def handle_info({:assistant_status, :still_waiting}, socket), do: {:noreply, assign(socket, messages: Chat.list_messages(), typing: true)}
  def handle_info({:assistant_message, %Message{}}, socket), do: {:noreply, assign(socket, messages: Chat.list_messages())}
  def handle_info({:assistant_status, :idle}, socket), do: {:noreply, assign(socket, typing: false)}
  def handle_info({:assistant_status, :error}, socket), do: {:noreply, assign(socket, typing: false, error: "Argus could not complete the response. Any dispatched actions may still have occurred.")}
  def handle_info(_other, socket), do: {:noreply, socket}

  defp sender_name("assistant"), do: "Argus"
  defp sender_name(sender), do: sender || "Unknown speaker"
  defp initials(sender), do: sender_name(sender) |> String.first() |> then(&(&1 || "?")) |> String.upcase()
  defp timestamp(%DateTime{} = time), do: Calendar.strftime(time, "%H:%M UTC")
  defp timestamp(_), do: ""
  defp day(%DateTime{} = time), do: Calendar.strftime(time, "%A, %B %d, %Y")
  defp day(_), do: "Undated"
  defp matches?(text, query), do: String.contains?(String.downcase(text || ""), String.downcase(query))

  defp timeline(messages, query, modality, sender) do
    messages
    |> Enum.filter(fn message ->
      source_matches =
        modality in ["all", message.modality] or
          (modality == "tools" and message.tool_calls != [])

      tool_text =
        Enum.map_join(message.tool_calls, " ", fn call ->
          "#{call.name} #{tool_detail(call.arguments)} #{result_detail(call.result)} #{tool_status(tool_status_key(call.result))}"
        end)

      source_matches and
        sender in ["all", message.sender] and
        matches?(
          "#{message.sender} #{message.text} #{message.thinking} #{tool_text}",
          query
        )
    end)
    |> Enum.chunk_by(&day(&1.inserted_at))
  end

  defp present?(value) do
    is_binary(value) and String.trim(value) != ""
  end

  defp tool_title("control_appliance"), do: "Appliance control"
  defp tool_title("read_appliance"), do: "Appliance read"
  defp tool_title("evaluate_math"), do: "Mathematical evaluation"

  defp tool_title(name) when is_binary(name) do
    name
    |> String.replace("_", " ")
    |> String.capitalize()
  end

  defp tool_title(_), do: "Unknown tool"

  defp tool_detail(arguments) when is_map(arguments) do
    arguments
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map_join(" · ", fn {key, value} ->
      label = key |> to_string() |> String.replace("_", " ") |> String.capitalize()
      "#{label}: #{format_tool_value(value)}"
    end)
  end

  defp tool_detail(_), do: ""

  defp format_tool_value(value) when is_binary(value), do: value
  defp format_tool_value(value), do: inspect(value)

  defp result_detail(%{"detail" => detail}) when not is_nil(detail), do: format_tool_value(detail)
  defp result_detail(_), do: ""

  defp tool_status("acknowledged"), do: "Acknowledged · State not verified"
  defp tool_status("dispatched"), do: "Dispatched · Not yet confirmed"
  defp tool_status("timed_out"), do: "Timed out"
  defp tool_status("unavailable"), do: "Not implemented"
  defp tool_status("failed"), do: "Could not execute"
  defp tool_status("finished"), do: "Finished"
  defp tool_status(_), do: "Outcome unknown"

  defp tool_status_key(%{"status" => status})
       when status in ["acknowledged", "dispatched", "finished", "failed", "timed_out", "unavailable"],
       do: status

  defp tool_status_key(_), do: "unknown"

  def render(assigns) do
    ~H"""
    <.shell active={:chat}>
      <div class="conversation-page">
        <header class="conversation-header">
          <div class="breadcrumb"><span>Residence</span><.glyph name="chevron"/><span>Conversation</span></div>
          <div class="conversation-heading"><div><p class="eyebrow">One shared dialogue</p><h1>Conversation</h1><p>The ongoing conversation between Argus and your home.</p></div><div class="conversation-presence"><span class={["presence-orb", @typing && "orb-working"]}></span><div><strong>Argus</strong><small>{if @typing, do: "Working on a request", else: "Shared conversation"}</small></div></div></div>
          <form class="conversation-filters" id="conversation-filters" phx-change="filter" phx-submit="filter">
            <label class="search-field"><.glyph name="search"/><input type="search" name="query" value={@query} placeholder="Search conversation" aria-label="Search conversation" phx-debounce="250"/></label>
            <label class="filter-field"><span>Source</span><select name="modality" aria-label="Message source"><option value="all" selected={@modality == "all"}>All activity</option><option value="typed" selected={@modality == "typed"}>Typed</option><option value="spoken" selected={@modality == "spoken"}>Voice</option><option value="tools" selected={@modality == "tools"}>Tools</option></select></label>
            <label class="filter-field"><span>Author</span><select name="sender" aria-label="Message author"><option value="all" selected={@sender == "all"}>Everyone</option><option :for={sender <- Enum.uniq(["assistant" | Enum.map(@messages, & &1.sender)])} value={sender} selected={@sender == sender}>{sender_name(sender)}</option></select></label>
          </form>
        </header>
        <div class="conversation-log" id="messages" phx-hook="ScrollBottom" role="log" aria-label="Household conversation">
          <div class="chat-empty" :if={@messages == []}>
            <span class="presence-orb"></span>
            <h2>I'm here.</h2>
            <p>Start a conversation with Argus.</p>
          </div>

          <p
            class="empty-results"
            :if={@messages != [] and
              timeline(@messages, @query, @modality, @sender) == []}
          >
            No activity matches your filters.
          </p>

          <section
            :for={group <- timeline(@messages, @query, @modality, @sender)}
            class="chat-day"
          >
            <div class="day-divider">
              <span>{day(hd(group).inserted_at)}</span>
            </div>

            <div :for={message <- group} id={"message-#{message.id}"}>
              <.message_row message={message}/>
            </div>
          </section>
          <div :if={@typing} class="chat-progress" role="status"><span class="presence-orb orb-working"></span><div><strong>Argus is processing your request</strong><small>Waiting for a response or action…</small></div><span class="typing-dots"><i></i><i></i><i></i></span></div>
          <div :if={@error} class="chat-error" role="alert"><.glyph name="alert"/>{@error}</div>
        </div>
        <div class="composer-region">
          <form id="chat-composer" class="composer" phx-submit="send">
            <textarea id="chat-textbox" name="text" placeholder="Speak your mind…" aria-label="Message Argus" rows="2" phx-hook="EnterToSend">{@input}</textarea>
            <button type="submit" class="send-button" aria-label="Send message"><.glyph name="send"/></button>
          </form>
          <div class="composer-foot"><span><.glyph name="conversation"/> Shared with the household</span><span>Enter to send · Shift + Enter for a new line</span></div>
          <p class="chat-disclaimer">Conversation history and tool requests are saved. Voice node identity is not available yet.</p>
        </div>
      </div>
    </.shell>
    """
  end

  attr :message, :map, required: true
  defp message_row(assigns) do
    ~H"""
    <article class={["chat-message", @message.sender == "assistant" && "from-argus", @message.modality == "spoken" && "voice-message"]}>
      <div class="message-avatar"><span :if={@message.sender == "assistant"} class="presence-orb small"></span><span :if={@message.sender != "assistant"}>{initials(@message.sender)}</span></div>
      <div class="message-content">
        <div class="message-meta"><strong>{sender_name(@message.sender)}</strong><span class="message-origin"><.glyph name={if @message.modality == "spoken", do: "mic", else: "keyboard"}/>{if @message.modality == "spoken", do: "Voice transcription", else: "Typed"}</span><time datetime={to_string(@message.inserted_at)}>{timestamp(@message.inserted_at)}</time></div>
        <div
          :if={present?(@message.thinking) or @message.tool_calls != []}
          class="response-steps"
        >
          <details :if={present?(@message.thinking)} class="message-thinking">
            <summary>Thinking</summary>
            <p>{@message.thinking}</p>
          </details>

          <.tool_row
            :for={call <- Enum.sort_by(@message.tool_calls, & &1.position)}
            call={call}
          />

          <div :if={present?(@message.text)} class="message-text">{@message.text}</div>
        </div>

        <div :if={not present?(@message.thinking) and @message.tool_calls == []} class="message-text">{@message.text}</div>
        <small :if={@message.modality == "spoken"} class="voice-caption">Originating node not recorded</small>
      </div>
    </article>
    """
  end

  attr :call, :map, required: true
  defp tool_row(assigns) do
    ~H"""
    <div class={["tool-event", "tool-#{tool_status_key(@call.result)}"]}>
      <.glyph name="tool"/>

      <div class="tool-body">
        <div class="tool-meta">
          <span>ARGUS · TOOL</span>
        </div>

        <strong>{tool_title(@call.name)}</strong>
        <p :if={present?(result_detail(@call.result))}>{result_detail(@call.result)}</p>
        <p :if={not present?(result_detail(@call.result)) and present?(tool_detail(@call.arguments))}>
          {tool_detail(@call.arguments)}
        </p>
        <details :if={present?(result_detail(@call.result)) and present?(tool_detail(@call.arguments))} class="tool-arguments">
          <summary>Arguments</summary>
          <p>{tool_detail(@call.arguments)}</p>
        </details>

        <span class="tool-result">
          {tool_status(tool_status_key(@call.result))}
        </span>
      </div>

      <.glyph :if={tool_status_key(@call.result) in ["failed", "timed_out"]} name="alert"/>
    </div>
    """
  end
end
