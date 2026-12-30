defmodule MastheadWeb.AdminLive.Console do
  @moduledoc "Platform-admin overview: manage all users, sites, themes and the curated theme tags."
  use MastheadWeb, :live_view

  import MastheadWeb.AdminLive.Components

  alias Masthead.{Accounts, Actions, Licenses, Modules, Sites, Themes}

  @default_filters %{users: :all, sites: :enabled, themes: :public}

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Admin",
       tab: :users,
       action_modal?: false,
       action_site: nil,
       manage_site: nil,
       manage_view: nil,
       users_filter: @default_filters.users,
       users_search: "",
       users_sort: nil,
       sites_filter: @default_filters.sites,
       sites_search: "",
       sites_sort: nil,
       themes_filter: @default_filters.themes,
       themes_search: "",
       themes_sort: nil,
       editing_tag_id: nil
     )}
  end

  # Tab, filter and search live in the URL (`/admin/:tab/:filter`,
  # `?filter=`, `?search=`), so views are shareable — the Growth drill-down
  # links accounts as `/admin/users/all?search=<email>`. Unknown values fall
  # back to the defaults.
  @impl true
  def handle_params(params, _uri, socket) do
    tab = parse_tab(params)
    socket = assign(socket, tab: tab)

    socket =
      case parse_filter(tab, params) do
        nil -> socket
        filter -> assign(socket, :"#{tab}_filter", filter)
      end

    socket =
      case params do
        %{"search" => search} when tab != :tags -> assign(socket, :"#{tab}_search", search)
        _ -> socket
      end

    {:noreply, load_data(socket)}
  end

  defp parse_tab(%{"tab" => tab}) when tab in ~w(users sites themes tags),
    do: String.to_existing_atom(tab)

  defp parse_tab(_params), do: :users

  defp parse_filter(tab, %{"filter" => filter}) do
    Enum.find_value(filter_options(tab), fn {value, _label} ->
      if Atom.to_string(value) == filter, do: value
    end)
  end

  defp parse_filter(_tab, _params), do: nil

  # Always include the filter segment: a bare `/admin/:tab` keeps whatever
  # filter is currently assigned, so e.g. "All" must link to `/users/all`
  # explicitly to reset it.
  defp admin_path(:tags, _filter), do: ~p"/admin/tags"
  defp admin_path(tab, filter), do: ~p"/admin/#{tab}/#{filter}"

  # Filter buttons offered per tab. The atoms match the context
  # `apply_filter/2` clauses; this list also whitelists the `:filter`
  # URL param in `parse_filter/2`.
  defp filter_options(:users),
    do: [
      {:all, "All"},
      {:verified, "Verified"},
      {:unverified, "Unverified"},
      {:disabled, "Disabled"},
      {:suspended, "Suspended"},
      {:admins, "Admins"}
    ]

  defp filter_options(:sites),
    do: [
      {:enabled, "Enabled"},
      {:disabled, "Disabled"},
      {:deleted, "Deleted"},
      {:paid, "Paid"},
      {:free, "Free"}
    ]

  defp filter_options(:tags), do: []

  defp filter_options(:themes),
    do: [
      {:public, "Public"},
      {:private, "Private"},
      {:built_in, "Built-in"}
    ]

  # Each tab shows at most this many rows; the overview is meant to be
  # narrowed with the filter + search, not paged through. The toolbar warns
  # when a list hits the cap so a hidden match doesn't read as "none".
  defp list_limit, do: 20

  defp manage(socket, id, view),
    do: assign(socket, manage_site: Sites.get_site!(id), manage_view: view)

  @impl true
  def handle_info({:site_managed, site}, socket) do
    open = socket.assigns.manage_site && site
    {:noreply, socket |> assign(manage_site: open) |> load_data()}
  end

  defp load_data(%{assigns: a} = socket) do
    assign(socket,
      users: Accounts.list_all_users(a.users_filter, a.users_search, list_limit(), a.users_sort),
      users_total: Accounts.count_all_users(a.users_filter, a.users_search),
      sites: Sites.list_all_sites(a.sites_filter, a.sites_search, list_limit(), a.sites_sort),
      sites_total: Sites.count_all_sites(a.sites_filter, a.sites_search),
      themes:
        Themes.list_all_themes(a.themes_filter, a.themes_search, list_limit(), a.themes_sort),
      themes_total: Themes.count_all_themes(a.themes_filter, a.themes_search),
      theme_tags: Themes.list_theme_tags_with_counts()
    )
  end

  @impl true
  def handle_event("switch_tab", %{"tab" => tab}, socket)
      when tab in ~w(users sites themes tags) do
    tab = String.to_existing_atom(tab)
    {:noreply, push_patch(socket, to: admin_path(tab, socket.assigns[:"#{tab}_filter"]))}
  end

  def handle_event("sort_list", %{"scope" => scope, "sort" => index}, socket) do
    tab = parse_tab(%{"tab" => scope})
    sort = tab |> sorts() |> pick_sort(index)
    {:noreply, socket |> assign(:"#{tab}_sort", sort) |> load_data()}
  end

  # ---- theme tags ----

  def handle_event("create_tag", %{"name" => name}, socket) do
    case Themes.create_theme_tag(%{"name" => name}) do
      {:ok, tag} ->
        {:noreply,
         socket
         |> put_flash(:info, "Tag \"#{tag.name}\" added.")
         |> load_data()}

      {:error, changeset} ->
        {:noreply, put_flash(socket, :error, tag_error(changeset))}
    end
  end

  def handle_event("edit_tag", %{"id" => id}, socket) do
    {:noreply, assign(socket, editing_tag_id: String.to_integer(id))}
  end

  def handle_event("cancel_tag", _params, socket) do
    {:noreply, assign(socket, editing_tag_id: nil)}
  end

  def handle_event("save_tag", %{"id" => id, "name" => name}, socket) do
    case id |> Themes.get_theme_tag!() |> Themes.update_theme_tag(%{"name" => name}) do
      {:ok, _tag} ->
        {:noreply, socket |> assign(editing_tag_id: nil) |> load_data()}

      {:error, changeset} ->
        {:noreply, put_flash(socket, :error, tag_error(changeset))}
    end
  end

  def handle_event("delete_tag", %{"id" => id}, socket) do
    {:ok, tag} = id |> Themes.get_theme_tag!() |> Themes.delete_theme_tag()

    {:noreply,
     socket
     |> put_flash(:info, "Tag \"#{tag.name}\" deleted.")
     |> load_data()}
  end

  # ---- users ----

  def handle_event("verify_user", %{"id" => id}, socket) do
    {:ok, _} = id |> Accounts.get_user!() |> Accounts.verify_user()

    {:noreply, socket |> put_flash(:info, "User verified.") |> load_data()}
  end

  def handle_event("disable_user", %{"id" => id}, socket) do
    {:ok, _} = id |> Accounts.get_user!() |> Accounts.disable_user()

    {:noreply, socket |> put_flash(:info, "User disabled.") |> load_data()}
  end

  def handle_event("enable_user", %{"id" => id}, socket) do
    {:ok, _} = id |> Accounts.get_user!() |> Accounts.enable_user()

    {:noreply, socket |> put_flash(:info, "User re-enabled.") |> load_data()}
  end

  # ---- sites ----

  def handle_event("disable_site", %{"id" => id}, socket) do
    {:ok, _} = id |> Sites.get_site!() |> Sites.disable_site()

    {:noreply, socket |> put_flash(:info, "Site disabled.") |> load_data()}
  end

  def handle_event("enable_site", %{"id" => id}, socket) do
    {:ok, _} = id |> Sites.get_site!() |> Sites.enable_site()

    {:noreply, socket |> put_flash(:info, "Site enabled.") |> load_data()}
  end

  def handle_event("delete_site", %{"id" => id}, socket) do
    {:ok, _} = id |> Sites.get_site!() |> Sites.soft_delete_site()

    {:noreply,
     socket
     |> put_flash(:info, "Site deleted (recoverable).")
     |> load_data()}
  end

  def handle_event("restore_site", %{"id" => id}, socket) do
    {:ok, _} = id |> Sites.get_site!() |> Sites.restore_site()

    {:noreply, socket |> put_flash(:info, "Site restored.") |> load_data()}
  end

  def handle_event("open_gift_modal", %{"site_id" => id}, socket),
    do: {:noreply, manage(socket, id, :gifts)}

  def handle_event("open_storage_modal", %{"site_id" => id}, socket),
    do: {:noreply, manage(socket, id, :storage)}

  def handle_event("close_manage_modal", _params, socket),
    do: {:noreply, assign(socket, manage_site: nil)}

  def handle_event("open_action_modal", %{"site_id" => id}, socket) do
    {:noreply, assign(socket, action_modal?: true, action_site: Sites.get_site!(id))}
  end

  def handle_event("close_action_modal", _params, socket) do
    {:noreply, assign(socket, action_modal?: false, action_site: nil)}
  end

  # ---- themes ----

  def handle_event("verify_theme", %{"id" => id}, socket) do
    {:ok, _} = id |> Themes.get_theme!() |> Themes.verify_theme()

    {:noreply, socket |> put_flash(:info, "Theme verified.") |> load_data()}
  end

  def handle_event("unverify_theme", %{"id" => id}, socket) do
    {:ok, _} = id |> Themes.get_theme!() |> Themes.unverify_theme()

    {:noreply,
     socket
     |> put_flash(:info, "Theme verification cleared.")
     |> load_data()}
  end

  # ---- filtering & search (users / sites / themes) ----

  def handle_event("switch_filter", %{"scope" => scope, "filter" => filter}, socket) do
    tab = parse_tab(%{"tab" => scope})
    filter = parse_filter(tab, %{"filter" => filter}) || @default_filters[tab]
    {:noreply, push_patch(socket, to: admin_path(tab, filter))}
  end

  def handle_event("search_list", %{"scope" => scope, "query" => query}, socket) do
    key = String.to_existing_atom("#{scope}_search")
    {:noreply, socket |> assign(key, query) |> load_data()}
  end

  def handle_event("create_action", %{"title" => title} = params, socket) do
    site = socket.assigns.action_site

    case Actions.create_custom_action(site, %{"title" => title, "message" => params["message"]}) do
      {:ok, _action} ->
        {:noreply,
         socket
         |> assign(action_modal?: false, action_site: nil)
         |> put_flash(:info, "Action added to #{site.name}.")}

      {:error, _changeset} ->
        {:noreply, put_flash(socket, :error, "A title is required.")}
    end
  end

  # ---- render ----

  defp sorts(:users) do
    [
      {"Newest first", nil},
      {"Oldest first", {:inserted_at, :asc}},
      {"Email, A to Z", {:email, :asc}},
      {"Email, Z to A", {:email, :desc}},
      {"Last login first", {:last_login_at, :desc}},
      {"Unverified first", {:confirmed_at, :desc}},
      {"Admins first", {:admin, :desc}}
    ]
  end

  defp sorts(:sites) do
    [
      {"Newest first", nil},
      {"Oldest first", {:inserted_at, :asc}},
      {"Name, A to Z", {:name, :asc}},
      {"Address, A to Z", {:slug, :asc}}
    ]
  end

  defp sorts(:themes) do
    [
      {"Newest first", nil},
      {"Name, A to Z", {:name, :asc}},
      {"Slug, A to Z", {:slug, :asc}},
      {"Built in first", {:source, :asc}}
    ]
  end

  defp sorts(_tab), do: []

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title="Admin"
      lede="Everyone and everything on this installation."
      current_user={@current_user}
      flash={@flash}
      active={:admin}
    >
      <div class="admin-tabs">
        <button
          :for={
            {id, label} <- [
              {:users, "Users"},
              {:sites, "Sites"},
              {:themes, "Themes"},
              {:tags, "Tags"}
            ]
          }
          type="button"
          phx-click="switch_tab"
          phx-value-tab={id}
          class={"admin-tab" <> if(@tab == id, do: " is-active", else: "")}
        >
          {label}
        </button>
      </div>

      <div :if={@tab == :users} class="admin-table-wrap">
        <.list_toolbar
          scope={:users}
          filter={@users_filter}
          options={filter_options(:users)}
          search={@users_search}
          placeholder="Search by email…"
          limit={list_limit()}
          truncated?={length(@users) == list_limit()}
          total={@users_total}
          sort={@users_sort}
          sorts={sorts(:users)}
        />
        <.rows>
          <.row :for={u <- @users} id={"user-#{u.id}"} title={u.email}>
            <:badge><span :if={u.admin} class="chip chip-neutral">Admin</span></:badge>
            <span>Joined <.relative_time at={u.inserted_at} /></span>
            <span :if={u.last_login_at}>Last login <.relative_time at={u.last_login_at} /></span>
            <:meta><.user_status user={u} /></:meta>
            <:menu>
              <button
                :if={not Accounts.User.confirmed?(u)}
                type="button"
                phx-click="verify_user"
                phx-value-id={u.id}
              >
                Verify
              </button>
              <button
                :if={not Accounts.User.disabled?(u)}
                type="button"
                class="is-danger"
                phx-click="disable_user"
                phx-value-id={u.id}
                data-confirm={"Disable #{u.email}? Their sites stop resolving."}
              >
                Disable
              </button>
              <button
                :if={Accounts.User.disabled?(u)}
                type="button"
                phx-click="enable_user"
                phx-value-id={u.id}
              >
                Enable
              </button>
            </:menu>
          </.row>
        </.rows>
      </div>

      <div :if={@tab == :sites} class="admin-table-wrap">
        <.list_toolbar
          scope={:sites}
          filter={@sites_filter}
          options={filter_options(:sites)}
          search={@sites_search}
          placeholder="Search by name…"
          limit={list_limit()}
          truncated?={length(@sites) == list_limit()}
          total={@sites_total}
          sort={@sites_sort}
          sorts={sorts(:sites)}
        />
        <.rows>
          <.row
            :for={s <- @sites}
            id={"site-#{s.id}"}
            title={s.name}
            navigate={if is_nil(s.deleted_at), do: ~p"/#{s.slug}"}
          >
            <span>{s.slug}</span>
            <span>Created <.relative_time at={s.inserted_at} /></span>
            <:meta>
              <span class={["pill", Licenses.pill_class(s)]}>{Licenses.label(s)}</span>
              <.site_status site={s} />
            </:meta>
            <:menu>
              <.link :if={is_nil(s.deleted_at)} navigate={~p"/#{s.slug}"}>
                Enter site
              </.link>
              <button
                type="button"
                phx-click="open_action_modal"
                phx-value-site_id={s.id}
              >
                Add action...
              </button>
              <button
                type="button"
                phx-click="open_gift_modal"
                phx-value-site_id={s.id}
              >
                {if Modules.enabled?(), do: "Pro and modules…", else: "Gift Pro…"}
              </button>
              <button
                type="button"
                phx-click="open_storage_modal"
                phx-value-site_id={s.id}
              >
                Storage limit…
              </button>

              <hr />

              <button
                :if={is_nil(s.disabled_at) and is_nil(s.deleted_at)}
                type="button"
                phx-click="disable_site"
                phx-value-id={s.id}
              >
                Disable
              </button>
              <button
                :if={not is_nil(s.disabled_at) and is_nil(s.deleted_at)}
                type="button"
                phx-click="enable_site"
                phx-value-id={s.id}
              >
                Enable
              </button>
              <button
                :if={is_nil(s.deleted_at)}
                type="button"
                class="is-danger"
                phx-click="delete_site"
                phx-value-id={s.id}
                data-confirm={"Delete #{s.name}? It's recoverable from here."}
              >
                Delete
              </button>
              <button
                :if={not is_nil(s.deleted_at)}
                type="button"
                phx-click="restore_site"
                phx-value-id={s.id}
              >
                Restore
              </button>
            </:menu>
          </.row>
        </.rows>
      </div>

      <div :if={@tab == :themes} class="admin-table-wrap">
        <.list_toolbar
          scope={:themes}
          filter={@themes_filter}
          options={filter_options(:themes)}
          search={@themes_search}
          placeholder="Search by name…"
          limit={list_limit()}
          truncated?={length(@themes) == list_limit()}
          total={@themes_total}
          sort={@themes_sort}
          sorts={sorts(:themes)}
        />
        <.rows>
          <.row :for={t <- @themes} id={"theme-#{t.id}"} title={t.name}>
            <span>{t.slug}</span>
            <span>v{t.version}</span>
            <span>{theme_owner(t)}</span>
            <:meta>
              <span :if={t.verified} class="chip chip-verified">Verified</span>
              <span :if={t.public and not t.verified}>Community</span>
              <span :if={t.source == "uploaded" and not t.public}>Private</span>
            </:meta>
            <:menu>
              <button
                :if={t.source == "uploaded" and not t.verified}
                type="button"
                phx-click="verify_theme"
                phx-value-id={t.id}
              >
                Verify
              </button>
              <button
                :if={t.source == "uploaded" and t.verified}
                type="button"
                phx-click="unverify_theme"
                phx-value-id={t.id}
              >
                Unverify
              </button>
              <a
                :if={t.source == "uploaded"}
                href={~p"/admin/themes/#{t.id}/download"}
              >
                Download
              </a>
              <button
                :if={t.source != "uploaded"}
                type="button"
                disabled
                title="Built-in themes live in the repo and can't be downloaded."
              >
                Download
              </button>
            </:menu>
          </.row>
        </.rows>
      </div>

      <div :if={@tab == :tags} class="admin-table-wrap">
        <div class="admin-toolbar">
          <div class="admin-toolbar-row">
            <p class="muted">
              The curated list theme authors pick from — up to {Masthead.Themes.Theme.max_tags()} per theme.
            </p>
            <form id="new-tag-form" phx-submit="create_tag" class="tag-add-form">
              <input
                type="text"
                name="name"
                placeholder="New tag…"
                maxlength="30"
                autocomplete="off"
                required
              />
              <button type="submit" class="btn btn-sm btn-primary">Add tag</button>
            </form>
          </div>
        </div>
        <.rows>
          <%= for {tag, count} <- @theme_tags do %>
            <li :if={@editing_tag_id == tag.id} id={"theme-tag-#{tag.id}"} class="row">
              <form
                id={"rename-tag-#{tag.id}"}
                phx-submit="save_tag"
                phx-value-id={tag.id}
                class="tag-add-form"
              >
                <input type="text" name="name" value={tag.name} maxlength="30" required />
                <button type="submit" class="btn btn-sm btn-primary">Save</button>
                <button type="button" class="btn btn-sm" phx-click="cancel_tag">Cancel</button>
              </form>
            </li>
            <.row :if={@editing_tag_id != tag.id} id={"theme-tag-#{tag.id}"} title={tag.name}>
              <span>{tag.slug}</span>
              <:meta>{themes_word(count)}</:meta>
              <:menu>
                <button type="button" phx-click="edit_tag" phx-value-id={tag.id}>
                  Rename
                </button>
                <button
                  type="button"
                  phx-click="delete_tag"
                  phx-value-id={tag.id}
                  data-confirm={"Delete \"#{tag.name}\"? It comes off #{themes_word(count)}."}
                >
                  Delete
                </button>
              </:menu>
            </.row>
          <% end %>
        </.rows>
      </div>
      <div
        :if={@action_modal?}
        class="dialog-backdrop"
        phx-window-keydown="close_action_modal"
        phx-key="Escape"
      >
        <button
          type="button"
          phx-click="close_action_modal"
          class="dialog-close-overlay"
          aria-label="Close"
          tabindex="-1"
        >
        </button>
        <div class="dialog">
          <header class="dialog-header">
            <h2>Add action{if @action_site, do: " — #{@action_site.name}"}</h2>
            <button
              type="button"
              phx-click="close_action_modal"
              class="dialog-close"
              aria-label="Close"
            >
              &times;
            </button>
          </header>

          <form phx-submit="create_action" class="dialog-form">
            <label>
              Title <input type="text" name="title" maxlength="80" autocomplete="off" required />
            </label>
            <label>
              Message <textarea
                name="message"
                maxlength="200"
                rows="3"
                placeholder="Optional detail shown under the title."
              ></textarea>
              <small>Appears as a pending action in the owner's checklist.</small>
            </label>
            <div class="dialog-footer">
              <button type="button" phx-click="close_action_modal" class="btn">Cancel</button>
              <button type="submit" class="btn btn-primary">Add action</button>
            </div>
          </form>
        </div>
      </div>
      <.live_component
        :if={@manage_site}
        module={MastheadWeb.AdminLive.SiteManager}
        id="site-manager"
        site={@manage_site}
        view={@manage_view}
      />
    </.shell>
    """
  end

  defp tag_error(%{errors: [{:slug, _} | _]}), do: "A tag with that name already exists."
  defp tag_error(_changeset), do: "A tag needs a name of up to 30 characters."

  defp themes_word(1), do: "1 theme"
  defp themes_word(count), do: "#{count} themes"

  attr :user, :map, required: true

  defp user_status(assigns) do
    {label, class} =
      cond do
        Accounts.User.disabled?(assigns.user) -> {"disabled", "pill-danger"}
        Accounts.User.suspended?(assigns.user) -> {"suspended", "pill-danger"}
        Accounts.User.confirmed?(assigns.user) -> {"verified", "pill-ok"}
        true -> {"unverified", "pill-warn"}
      end

    assigns = assign(assigns, label: label, class: class)

    ~H"""
    <span class={["pill", @class]}>{@label}</span>
    """
  end

  attr :site, :map, required: true

  defp site_status(assigns) do
    ~H"""
    <span class={["pill", site_status_class(@site)]}>{site_status_label(@site)}</span>
    """
  end

  defp site_status_label(%{deleted_at: at}) when at != nil, do: "deleted"
  defp site_status_label(%{disabled_at: at}) when at != nil, do: "disabled"
  defp site_status_label(_site), do: "active"

  defp site_status_class(%{deleted_at: at}) when at != nil, do: "pill-danger"
  defp site_status_class(%{disabled_at: at}) when at != nil, do: "pill-warn"
  defp site_status_class(_site), do: "pill-ok"

  defp theme_owner(%{source: "built_in"}), do: "Built in"
  defp theme_owner(%{owner: %{email: email}}), do: email
  defp theme_owner(_theme), do: "No owner"
end
