defmodule MastheadWeb.AdminLive.FormMessage do
  @moduledoc "One message a visitor sent. Opening it marks it as read."
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, :modules_enabled}

  import MastheadWeb.AdminLive.Components
  alias Masthead.Forms

  @impl true
  def mount(%{"id" => id, "message_id" => message_id}, _session, socket) do
    form = Forms.get_form!(socket.assigns.site.id, id)
    message = Forms.get_message!(form, message_id)
    if connected?(socket), do: Forms.mark_read(message)
    summary = Forms.summary(message)

    {:ok,
     assign(socket,
       page_title: "#{form.name}: #{summary.from}",
       form: form,
       message: message,
       summary: summary,
       neighbours: Forms.neighbours(message)
     )}
  end

  @impl true
  def handle_event("delete", _params, socket) do
    %{site: site, form: form, message: message} = socket.assigns
    Forms.delete_message(form, message.id)

    {:noreply,
     socket
     |> put_flash(:info, "The message is deleted.")
     |> push_navigate(to: ~p"/#{site.slug}/forms/#{form.id}/messages")}
  end

  # A visitor typed the address, so nothing in it may add a "?cc=" to the link.
  defp reply_link(email, form) do
    address = URI.encode(email, &(URI.char_unreserved?(&1) or &1 == ?@))
    "mailto:#{address}?subject=" <> URI.encode("Re: #{form.name}", &URI.char_unreserved?/1)
  end

  defp received(at), do: Calendar.strftime(at, "%-d %B %Y, %H:%M UTC")

  attr :id, :integer, default: nil
  attr :label, :string, required: true
  attr :form, :map, required: true
  attr :site, :map, required: true
  attr :icon, :string, required: true

  defp neighbour(assigns) do
    ~H"""
    <.link
      :if={@id}
      navigate={~p"/#{@site.slug}/forms/#{@form.id}/messages/#{@id}"}
      class="btn btn-add"
      title={@label}
    >
      <.icon name={@icon} class="size-4" />
      <span class="btn-add-label">{@label}</span>
    </.link>
    <button :if={is_nil(@id)} type="button" class="btn btn-add" title={@label} disabled>
      <.icon name={@icon} class="size-4" />
      <span class="btn-add-label">{@label}</span>
    </button>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title={@summary.from}
      width={:narrow}
      parents={[
        {"Forms", ~p"/#{@site.slug}/forms"},
        {@form.name, ~p"/#{@site.slug}/forms/#{@form.id}/messages"}
      ]}
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:forms}
    >
      <:actions>
        <.neighbour
          id={@neighbours.newer}
          label="Newer"
          icon="hero-chevron-up"
          form={@form}
          site={@site}
        />
        <.neighbour
          id={@neighbours.older}
          label="Older"
          icon="hero-chevron-down"
          form={@form}
          site={@site}
        />
      </:actions>

      <article class="message-detail">
        <header>
          <p class="muted">Received {received(@message.inserted_at)}</p>
          <div class="row-actions">
            <a
              :if={@summary.email}
              href={reply_link(@summary.email, @form)}
              class="btn btn-primary btn-sm"
            >
              Reply by email
            </a>
            <button
              type="button"
              class="btn btn-danger btn-sm"
              phx-click="delete"
              data-confirm="Delete this message?"
            >
              Delete
            </button>
          </div>
        </header>
        <dl>
          <div :for={answer <- @message.answers}>
            <dt>{answer["label"]}</dt>
            <dd :if={answer["value"] != ""} phx-no-format>{answer["value"]}</dd>
            <dd :if={answer["value"] == ""} class="muted">Not filled in</dd>
          </div>
        </dl>
      </article>
    </.shell>
    """
  end
end
