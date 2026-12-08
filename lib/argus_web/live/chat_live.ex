defmodule ArgusWeb.ChatLive do
  use ArgusWeb, :live_view
  import ArgusWeb.StewardComponents
  alias Argus.Chat
  alias Argus.Chat.Message

  @topic "chat:global"

  def mount(_params, _session, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Argus.PubSub, @topic)
    {:ok, assign(socket, messages: Chat.list_messages(), events: [], input: "", typing: false,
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
  def handle_info({:assistant_message, %Message{}}, socket), do: {:noreply, assign(socket, messages: Chat.list_messages(), typing: false)}
  def handle_info({:assistant_status, :idle}, socket), do: {:noreply, assign(socket, typing: false)}
  def handle_info({:assistant_status, :error}, socket), do: {:noreply, assign(socket, typing: false, error: "Argus could not complete the response. Any dispatched actions may still have occurred.")}
  def handle_info({:assistant_tool, event}, socket) do
    # Live execution details are deliberately not represented as persisted messages.
    events = [event | Enum.reject(socket.assigns.events, &(&1.id == event.id))] |> Enum.take(100)
    {:noreply, assign(socket, events: events)}
  end
  def handle_info(_other, socket), do: {:noreply, socket}

  defp sender_name("assistant"), do: "Argus"
  defp sender_name(sender), do: sender || "Unknown speaker"
  defp initials(sender), do: sender_name(sender) |> String.first() |> then(&(&1 || "?")) |> String.upcase()
  defp timestamp(%DateTime{} = time), do: Calendar.strftime(time, "%H:%M UTC")
  defp timestamp(_), do: ""
  defp day(%DateTime{} = time), do: Calendar.strftime(time, "%A, %B %d, %Y")
  defp day(_), do: "Undated"
  defp sort_time(%DateTime{} = time), do: DateTime.to_unix(time, :microsecond)
  defp sort_time(_), do: 0
  defp matches?(text, query), do: String.contains?(String.downcase(text || ""), String.downcase(query))

  defp timeline(messages, events, query, modality, sender) do
    message_rows =
      for message <- messages,
          modality in ["all", message.modality],
          sender in ["all", message.sender],
          matches?("#{message.sender} #{message.text}", query) do
        %{kind: :message, time: message.inserted_at, key: "message-#{message.id}", message: message}
      end
    event_rows =
      for event <- events, modality in ["all", "tools"], sender in ["all", "assistant"], matches?("#{event.title} #{event.detail}", query) do
        %{kind: :tool, time: event.time, key: "tool-#{event.id}", event: event}
      end
    (message_rows ++ event_rows)
    |> Enum.sort_by(&{sort_time(&1.time), &1.key})
    |> Enum.chunk_by(&day(&1.time))
  end

  defp tool_status(:running), do: "Working"
  defp tool_status(:dispatched), do: "Dispatched · Not yet confirmed"
  defp tool_status(:unavailable), do: "Not implemented"
  defp tool_status(:failed), do: "Could not execute"
  defp tool_status(_), do: "Finished"

  def render(assigns) do
    ~H"""
    <.shell active={:chat}>
      <div class="conversation-page">
        <header class="conversation-header">
          <div class="breadcrumb"><span>Residence</span><.glyph name="chevron"/><span>Conversation</span></div>
          <div class="conversation-heading"><div><p class="eyebrow">One shared dialogue</p><h1>Conversation</h1><p>The ongoing conversation between Argus and your home.</p></div><div class="conversation-presence"><span class={["presence-orb", @typing && "orb-working"]}></span><div><strong>Argus</strong><small>{if @typing, do: "Working on a request", else: "Shared conversation"}</small></div></div></div>
          <form class="conversation-filters" id="conversation-filters" phx-change="filter" phx-submit="filter">
            <label class="search-field"><.glyph name="search"/><input type="search" name="query" value={@query} placeholder="Search conversation" aria-label="Search conversation" phx-debounce="250"/></label>
            <label class="filter-field"><span>Source</span><select name="modality" aria-label="Message source"><option value="all" selected={@modality == "all"}>All activity</option><option value="typed" selected={@modality == "typed"}>Typed</option><option value="spoken" selected={@modality == "spoken"}>Voice</option><option value="tools" selected={@modality == "tools"}>Live tools</option></select></label>
            <label class="filter-field"><span>Author</span><select name="sender" aria-label="Message author"><option value="all" selected={@sender == "all"}>Everyone</option><option :for={sender <- Enum.uniq(["assistant" | Enum.map(@messages, & &1.sender)])} value={sender} selected={@sender == sender}>{sender_name(sender)}</option></select></label>
          </form>
        </header>
        <div class="conversation-log" id="messages" phx-hook="ScrollBottom" role="log" aria-label="Household conversation">
          <div class="chat-empty" :if={@messages == [] and @events == []}><span class="presence-orb"></span><h2>I'm here.</h2><p>Start a conversation with Argus.</p></div>
          <p class="empty-results" :if={(@messages != [] or @events != []) and timeline(@messages, @events, @query, @modality, @sender) == []}>No activity matches your filters.</p>
          <section :for={group <- timeline(@messages, @events, @query, @modality, @sender)} class="chat-day">
            <div class="day-divider"><span>{day(hd(group).time)}</span></div>
            <div :for={row <- group} id={row.key}>
              <.message_row :if={row.kind == :message} message={row.message}/>
              <.tool_row :if={row.kind == :tool} event={row.event}/>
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
          <p class="chat-disclaimer">Message history is saved. Tool activity is visible live in this session only. Voice node identity is not available yet.</p>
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
        <div class="message-text">{@message.text}</div>
        <small :if={@message.modality == "spoken"} class="voice-caption">Originating node not recorded</small>
      </div>
    </article>
    """
  end

  attr :event, :map, required: true
  defp tool_row(assigns) do
    ~H"""
    <article class={["tool-event", "tool-#{@event.status}"]}>
      <.glyph name="tool"/><div class="tool-body"><div class="tool-meta"><span>ARGUS · TOOL</span><time>{timestamp(@event.time)}</time></div><strong>{@event.title}</strong><p>{@event.detail}</p><span class="tool-result">{tool_status(@event.status)}</span></div><.glyph :if={@event.status == :failed} name="alert"/>
    </article>
    """
  end
end
