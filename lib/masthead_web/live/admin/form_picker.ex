defmodule MastheadWeb.AdminLive.FormPicker do
  @moduledoc """
  The content editor's "Insert form" tool: a button and a list of the site's
  forms. The chosen one lands in the editor as its embed, at the cursor.

  Renders nothing while the site doesn't have the forms module.
  """
  use MastheadWeb, :live_component

  alias Masthead.{Forms, Modules}

  @impl true
  def mount(socket), do: {:ok, assign(socket, open?: false, forms: [])}

  @impl true
  def update(assigns, socket) do
    {:ok,
     socket
     |> assign(assigns)
     |> assign_new(:on?, fn -> Modules.on?(assigns.site, "forms") end)}
  end

  @impl true
  def handle_event("open", _params, socket),
    do: {:noreply, assign(socket, open?: true, forms: Forms.list_forms(socket.assigns.site.id))}

  def handle_event("close", _params, socket), do: {:noreply, assign(socket, open?: false)}

  def handle_event("select", %{"slug" => slug}, socket) do
    embed = %{id: socket.assigns.editor_id, text: "[form:#{slug}]", block: true}
    {:noreply, socket |> assign(open?: false) |> push_event("editor_insert", embed)}
  end

  defp field_count(%{fields: [_field]}), do: "1 field"
  defp field_count(%{fields: fields}), do: "#{length(fields)} fields"

  @impl true
  def render(assigns) do
    ~H"""
    <div id={@id} class="form-picker">
      <button :if={@on?} type="button" class="btn btn-block" phx-click="open" phx-target={@myself}>
        <.icon name="hero-inbox" class="icon" /> Insert form
      </button>
      <div
        :if={@open?}
        class="dialog-backdrop"
        phx-window-keydown="close"
        phx-key="Escape"
        phx-target={@myself}
      >
        <button
          type="button"
          phx-click="close"
          phx-target={@myself}
          class="dialog-close-overlay"
          aria-label="Close"
          tabindex="-1"
        >
        </button>
        <div class="dialog" role="dialog" aria-modal="true" aria-labelledby={@id <> "-title"}>
          <header class="dialog-header">
            <h2 id={@id <> "-title"}>Insert form</h2>
            <button
              type="button"
              phx-click="close"
              phx-target={@myself}
              class="dialog-close"
              aria-label="Close"
            >
              &times;
            </button>
          </header>
          <div class="dialog-body">
            <ul :if={@forms != []} class="form-picker-list">
              <li :for={form <- @forms}>
                <button
                  type="button"
                  phx-click="select"
                  phx-value-slug={form.slug}
                  phx-target={@myself}
                >
                  <span>{form.name}</span>
                  <span class="muted">{field_count(form)}</span>
                </button>
              </li>
            </ul>
            <p :if={@forms == []} class="muted">This site has no forms yet.</p>
          </div>
          <div class="dialog-footer">
            <%!-- A new tab, so nothing unsaved in the editor is lost. --%>
            <a
              href={~p"/#{@site.slug}/forms/new"}
              target="_blank"
              rel="noopener"
              class="btn"
              phx-click="close"
              phx-target={@myself}
            >
              Make a new form
            </a>
          </div>
        </div>
      </div>
    </div>
    """
  end
end
