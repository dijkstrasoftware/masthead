defmodule MastheadWeb.AdminLive.FormIndex do
  @moduledoc """
  A site's forms. Also open when the module is off, because the messages stay the
  owner's to read and delete.
  """
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, :modules_enabled}

  import MastheadWeb.AdminLive.Components
  alias Masthead.{Forms, Modules}

  @impl true
  def mount(_params, _session, socket) do
    site = socket.assigns.site

    {:ok,
     assign(socket,
       page_title: "Forms — #{site.name}",
       on?: Modules.on?(site, "forms"),
       forms: Forms.list_forms(site.id),
       left: Forms.messages_left(site)
     )}
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    site = socket.assigns.site
    {:ok, form} = site.id |> Forms.get_form!(id) |> Forms.delete_form()

    {:noreply,
     socket
     |> assign(forms: Forms.list_forms(site.id))
     |> put_flash(:info, "The form #{form.name} and its messages are deleted.")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title="Forms"
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:forms}
    >
      <:actions>
        <.link :if={@on?} navigate={~p"/#{@site.slug}/forms/new"} class="btn btn-primary btn-add">
          <span class="btn-add-icon" aria-hidden="true">+</span>
          <span class="btn-add-label">New form</span>
        </.link>
      </:actions>

      <p :if={not @on?} class="module-notice">
        Forms is off, so visitors don't see these.
        <.link navigate={~p"/#{@site.slug}/modules"}>Turn it on under Modules</.link>
      </p>
      <p :if={@on? and @left != :unlimited} class="muted module-lede">
        {@left} of {Forms.free_limit()} free messages left this month. With a site license there is no limit.
      </p>

      <table :if={@forms != []} class="table table-cards">
        <thead>
          <tr>
            <th>Form</th>
            <th>Put it on a page</th>
            <th>Messages</th>
            <th class="actions-cell"></th>
          </tr>
        </thead>
        <tbody>
          <tr
            :for={form <- @forms}
            id={"form-#{form.id}"}
            class="row-link"
            phx-click={JS.navigate(~p"/#{@site.slug}/forms/#{form.id}/messages")}
          >
            <td>
              <span class="row-title">{form.name}</span>
              <div class="muted">/forms/{form.slug}</div>
            </td>
            <td data-label="Put it on a page"><code>[form:{form.slug}]</code></td>
            <td data-label="Messages">
              {form.message_count}
              <span :if={form.unread_count > 0} class="pill pill-ok">{form.unread_count} new</span>
            </td>
            <td class="actions-cell">
              <div class="row-actions">
                <button
                  type="button"
                  phx-click={JS.navigate(~p"/#{@site.slug}/forms/#{form.id}/messages")}
                  class="btn btn-sm"
                >
                  Messages
                </button>
                <button
                  :if={@on?}
                  type="button"
                  phx-click={JS.navigate(~p"/#{@site.slug}/forms/#{form.id}/edit")}
                  class="btn btn-sm"
                >
                  Edit
                </button>
                <button
                  type="button"
                  phx-click="delete"
                  phx-value-id={form.id}
                  data-confirm={"Delete the form \"#{form.name}\" and its #{form.message_count} messages?"}
                  class="btn btn-danger btn-sm"
                >
                  Delete
                </button>
              </div>
            </td>
          </tr>
        </tbody>
      </table>

      <div :if={@forms == []} class="empty-state">
        <h2>No forms yet</h2>
        <p>Make a contact or order form and put it on any page. Messages arrive here and by email.</p>
        <.link :if={@on?} navigate={~p"/#{@site.slug}/forms/new"} class="btn btn-primary">
          + New form
        </.link>
      </div>
    </.shell>
    """
  end
end
