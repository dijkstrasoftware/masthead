defmodule MastheadWeb.AdminLive.FormMessages do
  @moduledoc "What visitors sent with one form, newest first. Each opens on a page of its own."
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, :modules_enabled}

  import MastheadWeb.AdminLive.Components
  alias Masthead.Forms

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    form = Forms.get_form!(socket.assigns.site.id, id)
    messages = Forms.list_messages(form)

    {:ok, assign(socket, page_title: "#{form.name}: messages", form: form, messages: messages)}
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    Forms.delete_message(socket.assigns.form, id)
    {:noreply, assign(socket, messages: Forms.list_messages(socket.assigns.form))}
  end

  def handle_event("delete_all", _params, socket) do
    Forms.delete_messages(socket.assigns.form)
    {:noreply, assign(socket, messages: [])}
  end

  attr :message, :map, required: true
  attr :path, :string, required: true

  defp message_row(assigns) do
    assigns = assign(assigns, :summary, Forms.summary(assigns.message))

    ~H"""
    <.row
      id={"message-#{@message.id}"}
      title={@summary.from}
      navigate={"#{@path}/#{@message.id}"}
      class={is_nil(@message.read_at) && "row-unread"}
    >
      <span :if={@summary.email}>{@summary.email}</span>
      <span class="message-short">{@summary.preview}</span>
      <:meta>
        <span :if={is_nil(@message.read_at)} class="pill pill-ok">New</span>
        <.relative_time at={@message.inserted_at} />
      </:meta>
      <:menu>
        <.link navigate={"#{@path}/#{@message.id}"}>Read</.link>
        <button
          type="button"
          class="is-danger"
          phx-click="delete"
          phx-value-id={@message.id}
          data-confirm="Delete this message?"
        >
          Delete
        </button>
      </:menu>
    </.row>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title={@form.name}
      lede="Messages visitors sent with this form."
      parents={[{"Forms", ~p"/#{@site.slug}/forms"}]}
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:forms}
    >
      <:actions>
        <a
          :if={@messages != []}
          href={~p"/#{@site.slug}/forms/#{@form.id}/messages.csv"}
          class="btn btn-add"
          title="Download CSV"
        >
          <.icon name="hero-arrow-down-tray" class="size-4" />
          <span class="btn-add-label">Download CSV</span>
        </a>
        <button
          :if={@messages != []}
          type="button"
          class="btn btn-danger btn-add"
          title="Delete all"
          phx-click="delete_all"
          data-confirm={"Delete all #{length(@messages)} messages? This can't be undone."}
        >
          <.icon name="hero-trash" class="size-4" />
          <span class="btn-add-label">Delete all</span>
        </button>
      </:actions>

      <.rows :if={@messages != []}>
        <.message_row
          :for={message <- @messages}
          message={message}
          path={~p"/#{@site.slug}/forms/#{@form.id}/messages"}
        />
      </.rows>

      <div :if={@messages == []} class="empty-state">
        <h2>No messages yet</h2>
        <p>What visitors send with this form shows up here.</p>
      </div>
    </.shell>
    """
  end
end
