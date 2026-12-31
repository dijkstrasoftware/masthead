defmodule MastheadWeb.AdminLive.Components do
  @moduledoc "Shared HEEx components for admin LiveViews."
  use Phoenix.Component
  use MastheadWeb, :verified_routes

  import MastheadWeb.MarketingComponents

  alias Masthead.Accounts
  alias Masthead.Accounts.User
  alias Masthead.Actions
  alias Masthead.Modules
  alias Masthead.Themes.Support
  alias Phoenix.LiveView.JS

  # Every part of the admin has an icon and a color of its own.
  @areas %{
    overview: {"hero-home", "blue"},
    stats: {"hero-chart-bar", "violet"},
    checklist: {"hero-check-circle", "green"},
    posts: {"hero-pencil-square", "pink"},
    pages: {"hero-document-text", "violet"},
    uploads: {"hero-photo", "teal"},
    forms: {"hero-inbox", "blue"},
    products: {"hero-shopping-bag", "amber"},
    orders: {"hero-credit-card", "green"},
    bookings: {"hero-calendar-days", "pink"},
    theme: {"hero-paint-brush", "violet"},
    users: {"hero-users", "teal"},
    modules: {"hero-puzzle-piece", "amber"},
    settings: {"hero-cog-6-tooth", "blue"},
    sites: {"hero-squares-2x2", "blue"},
    marketplace: {"hero-building-storefront", "pink"},
    themes: {"hero-paint-brush", "violet"},
    account: {"hero-user-circle", "teal"},
    admin: {"hero-shield-check", "violet"},
    growth: {"hero-chart-bar", "green"}
  }

  defp area_icon(active), do: elem(Map.get(@areas, active, {nil, nil}), 0)

  @doc "The class for the color of a part of the admin, named as `active` in `shell/1`."
  def tint_class(active), do: "tint-" <> area_tint(active)

  defp area_tint(active), do: elem(Map.get(@areas, active, {nil, "blue"}), 1)

  attr :title, :string, default: nil

  attr :parents, :list,
    default: [],
    doc: "The pages above this one as `{label, path}`, topmost first, shown before the title."

  attr :lede, :string, default: nil, doc: "One line under the title: what the page is for."

  attr :width, :atom,
    default: :wide,
    doc: ":narrow for settings, :wide for lists, :full for editors and dashboards"

  attr :site, :map, default: nil
  attr :current_user, :map, default: nil
  attr :flash, :map, default: %{}

  attr :active, :atom,
    default: nil,
    doc:
      ":overview | :stats | :posts | :pages | :uploads | :theme | :users | :settings | :checklist | :modules | :forms | :products | :orders | :bookings | :sites | :marketplace | :themes | :account | :admin | :growth"

  attr :action_count, :integer,
    default: nil,
    doc:
      "Pending-action count for the checklist badge. Pass a tracked assign from " <>
        "LiveViews that mutate actions in-page (so the badge stays live); otherwise " <>
        "it is computed from the site."

  attr :present_users, :list,
    default: [],
    doc: "Other members currently viewing this site (from Presence via the :load_site hook)."

  slot :inner_block, required: true
  slot :actions
  slot :title_meta

  def shell(assigns) do
    ~H"""
    <div id="admin-shell" class="admin-shell">
      <%!-- Mobile-only top bar. The hamburger opens the off-canvas sidebar
            drawer; the bar and drawer behaviour are hidden at desktop widths
            via CSS, where the sidebar is a normal fixed column. --%>
      <header class="admin-topbar">
        <button
          type="button"
          class="hamburger"
          aria-label="Open menu"
          aria-controls="admin-sidebar"
          phx-click={JS.add_class("nav-open", to: "#admin-shell")}
        >
          <.icon_menu />
        </button>
        <.link navigate={~p"/sites"} class="topbar-brand">
          <img src={~p"/images/logo.png"} alt="Masthead" class="brand-logo" />
          <span class="brand-name">Masthead</span>
        </.link>
        <span :if={@site} class="topbar-site">{@site.name}</span>
      </header>

      <%!-- Backdrop behind the open drawer; tapping it closes the menu. --%>
      <div class="sidebar-overlay" aria-hidden="true" phx-click={close_nav()}></div>

      <aside id="admin-sidebar" class="admin-sidebar">
        <div class="sidebar-brand">
          <.link navigate={~p"/sites"} class="brand">
            <img src={~p"/images/logo.png"} alt="Masthead" class="brand-logo" />
            <span class="brand-name">Masthead</span>
          </.link>
          <button
            type="button"
            class="sidebar-close"
            aria-label="Close menu"
            phx-click={close_nav()}
          >
            <.icon_close />
          </button>
          <p class="sidebar-version">v{Application.spec(:masthead, :vsn)}</p>
          <p :if={@site} class="sidebar-site">
            <span class="sidebar-site-name">{@site.name}</span>
            <span class={["sidebar-pill", sidebar_pill_class(@site)]}>
              {site_chip_label(@site)}
            </span>
          </p>
        </div>

        <nav class="sidebar-nav">
          <%= if @site do %>
            <.nav_link href={~p"/#{@site.slug}"} label="Overview" active={@active == :overview}>
              <.icon_home />
            </.nav_link>
            <.nav_link
              href={~p"/#{@site.slug}/stats"}
              label="Statistics"
              active={@active == :stats}
              data-feature="stats"
            >
              <.icon_chart />
            </.nav_link>
            <.nav_link
              href={~p"/#{@site.slug}/checklist"}
              label="Checklist"
              active={@active == :checklist}
              badge={@action_count || Actions.count_pending(@site)}
            >
              <.icon_check />
            </.nav_link>
            <.nav_link href={~p"/#{@site.slug}/posts"} label="Posts" active={@active == :posts}>
              <.icon_doc />
            </.nav_link>
            <.nav_link href={~p"/#{@site.slug}/pages"} label="Pages" active={@active == :pages}>
              <.icon_page />
            </.nav_link>
            <.nav_link href={~p"/#{@site.slug}/uploads"} label="Uploads" active={@active == :uploads}>
              <.icon_image />
            </.nav_link>
            <.live_component
              module={MastheadWeb.AdminLive.ModuleNav}
              id="module-nav"
              site={@site}
              active={@active}
            />

            <.nav_group label="Manage" open={@active in [:theme, :users, :modules, :settings]}>
              <.nav_link href={~p"/#{@site.slug}/theme"} label="Theme" active={@active == :theme}>
                <.icon_palette />
              </.nav_link>
              <.nav_link href={~p"/#{@site.slug}/users"} label="Users" active={@active == :users}>
                <.icon_users />
              </.nav_link>
              <.nav_link
                :if={Masthead.Modules.enabled?()}
                href={~p"/#{@site.slug}/modules"}
                label="Modules"
                active={@active == :modules}
              >
                <MastheadWeb.CoreComponents.icon name="hero-puzzle-piece" class="icon" />
              </.nav_link>
              <.nav_link
                href={~p"/#{@site.slug}/settings"}
                label="Settings"
                active={@active == :settings}
              >
                <.icon_cog />
              </.nav_link>
            </.nav_group>

            <div class="sidebar-divider"></div>

            <a
              class="nav-item nav-external"
              href={MastheadWeb.ViewTracker.opt_out_url(@site)}
              target="_blank"
              rel="noopener"
              phx-click={close_nav()}
            >
              <.icon_external />
              <span>View site</span>
            </a>

            <.nav_link href={~p"/sites"} label="All sites" active={false}>
              <.icon_grid />
            </.nav_link>
          <% else %>
            <.nav_link href={~p"/sites"} label="Your sites" active={@active == :sites}>
              <.icon_grid />
            </.nav_link>

            <.nav_link href={~p"/marketplace"} label="Marketplace" active={@active == :marketplace}>
              <.icon_store />
            </.nav_link>

            <.nav_link
              :if={@current_user && @current_user.admin}
              href={~p"/admin"}
              label="Admin"
              active={@active == :admin}
            >
              <.icon_shield />
            </.nav_link>

            <.nav_link
              :if={@current_user && @current_user.admin}
              href={~p"/admin/growth"}
              label="Growth"
              active={@active == :growth}
            >
              <.icon_chart />
            </.nav_link>

            <div class="sidebar-external">
              <.external_link href="https://docs.masthead.site" label="Docs">
                <.icon_book />
              </.external_link>
              <.external_link href="https://blog.masthead.site" label="Blog">
                <.icon_newspaper />
              </.external_link>
              <.external_link href="https://discord.gg/M3Df9rNbC" label="Discord">
                <.icon_discord />
              </.external_link>
            </div>
          <% end %>
        </nav>

        <div :if={@current_user} class="sidebar-user">
          <.link
            navigate={~p"/account"}
            class={["sidebar-account", @active == :account && "active"]}
            title="Account settings"
            phx-click={close_nav()}
          >
            <.user_avatar user={@current_user} />
            <span class="user-email">{@current_user.display_name}</span>
            <.icon_cog />
          </.link>
          <.link href={~p"/logout"} method="delete" class="logout-link" title="Log out">
            <.icon_logout />
          </.link>
        </div>
      </aside>

      <main class="admin-content">
        <div class={["page", "page-#{@width}", tint_class(@active)]}>
          <header
            :if={@title || @actions != [] || @title_meta != [] || @present_users != []}
            class="page-head"
          >
            <.tile :if={area_icon(@active)} icon={area_icon(@active)} class="page-head-icon" />
            <div class="page-head-text">
              <.breadcrumbs :if={@parents != []} parents={@parents} />
              <div class="page-head-title">
                <h1 :if={@title}>{@title}</h1>
                {render_slot(@title_meta)}
                <.presence_cluster :if={@present_users != []} users={@present_users} />
              </div>
              <p :if={@lede} class="page-lede">{@lede}</p>
            </div>
            <div class="actions">{render_slot(@actions)}</div>
          </header>

          <.unconfirmed_banner :if={@current_user} user={@current_user} />

          <.flash_toasts flash={@flash} />

          {render_slot(@inner_block)}
        </div>
      </main>

      <%!-- Site-scoped, so it only exists where there is content to search.
            Self-contained: no host LiveView wiring needed. --%>
      <.live_component
        :if={@site}
        module={MastheadWeb.AdminLive.CommandPalette}
        id="command-palette"
        site={@site}
      />
    </div>
    """
  end

  attr :icon, :string, required: true
  attr :class, :any, default: nil, doc: "`tint-pink` and such for another color than the page's"

  @doc "An icon on a small square in the color of the page."
  def tile(assigns) do
    ~H"""
    <span class={["tile", @class]} aria-hidden="true">
      <MastheadWeb.CoreComponents.icon name={@icon} class="tile-icon" />
    </span>
    """
  end

  attr :title, :string, default: nil
  attr :current_user, :map, default: nil
  attr :flash, :map, default: %{}
  attr :active, :atom, default: nil
  slot :inner_block, required: true
  slot :actions
  slot :title_meta

  attr :parents, :list, default: []
  attr :lede, :string, default: nil

  @doc """
  Chrome for the marketplace, the one page that serves signed-in users and
  visitors alike. The body is the same either way; only the frame differs —
  the admin sidebar for a member, the homepage's nav and footer for a
  visitor, so arriving from the front page doesn't feel like a different site.
  """
  def marketplace_shell(%{current_user: nil} = assigns), do: public_shell(assigns)

  def marketplace_shell(assigns) do
    ~H"""
    <.shell
      title={@title}
      parents={@parents}
      lede={@lede}
      width={:full}
      current_user={@current_user}
      flash={@flash}
      active={:marketplace}
    >
      <:title_meta>{render_slot(@title_meta)}</:title_meta>
      <:actions>{render_slot(@actions)}</:actions>
      {render_slot(@inner_block)}
    </.shell>
    """
  end

  defp public_shell(assigns) do
    ~H"""
    <div class="public-shell landing-home">
      <div class="home-top">
        <.marketing_nav active={:marketplace} />

        <header :if={@title || @actions != [] || @title_meta != []} class="public-hero">
          <div class="home-wrap public-hero-inner">
            <div class="page-head-title">
              <h1 :if={@title}>{@title}</h1>
              {render_slot(@title_meta)}
            </div>
            <div class="actions">
              {render_slot(@actions)}
            </div>
          </div>
        </header>
      </div>

      <main class="public-content">
        <.flash_toasts flash={@flash} />
        {render_slot(@inner_block)}
      </main>

      <.marketing_footer />
    </div>
    """
  end

  attr :parents, :list, required: true

  # The way back up.
  defp breadcrumbs(assigns) do
    ~H"""
    <nav class="breadcrumbs" aria-label="Breadcrumb">
      <.link :for={{label, path} <- @parents} navigate={path}>{label}</.link>
    </nav>
    """
  end

  attr :flash, :map, required: true

  @doc "Transient info/error toasts. Both shells show them the same way."
  def flash_toasts(assigns) do
    ~H"""
    <div class="flash-toasts" aria-live="polite">
      <div
        :if={Phoenix.Flash.get(@flash, :info)}
        id="toast-info"
        class="flash-toast flash-toast-info"
        phx-hook="FlashToast"
        data-key="info"
        role="status"
      >
        {Phoenix.Flash.get(@flash, :info)}
      </div>
      <div
        :if={Phoenix.Flash.get(@flash, :error)}
        id="toast-error"
        class="flash-toast flash-toast-error"
        phx-hook="FlashToast"
        data-key="error"
        role="alert"
      >
        {Phoenix.Flash.get(@flash, :error)}
      </div>
    </div>
    """
  end

  attr :user, :map, required: true

  @doc """
  Persistent reminder shown to signed-in users whose email is not yet
  confirmed. Renders nothing once confirmed. The resend action posts to
  `/confirm`; the controller is enumeration-safe.
  """
  def unconfirmed_banner(assigns) do
    ~H"""
    <div :if={not User.confirmed?(@user)} class="account-banner" role="status">
      <p>
        Please confirm your email address. We sent a link to <strong>{@user.email}</strong>. Unconfirmed accounts are suspended after 30 days.
      </p>
      <.link href={~p"/confirm"} method="post" class="account-banner-btn">
        Resend confirmation
      </.link>
    </div>
    """
  end

  attr :change, :atom, default: nil, doc: ":updated | :deleted | nil"
  attr :reload_to, :string, default: nil

  @doc """
  Banner shown in a post/page editor when someone else changed or deleted the
  record being edited. `phx-click=\"dismiss_external_change\"` is handled by
  the editor LiveView.
  """
  def external_change_banner(assigns) do
    ~H"""
    <div :if={@change} class="account-banner" role="alert">
      <p :if={@change == :updated}>
        Someone else changed this while you had it open. <.link
          :if={@reload_to}
          navigate={@reload_to}
          class="account-banner-link"
        >
          Reload to see the latest
        </.link>.
      </p>
      <p :if={@change == :deleted}>
        Someone else deleted this. Your changes can no longer be saved here.
      </p>
      <button type="button" phx-click="dismiss_external_change" class="account-banner-btn">
        Dismiss
      </button>
    </div>
    """
  end

  attr :label, :string, required: true
  attr :open, :boolean, required: true, doc: "whether it starts open, for the page inside it"
  slot :inner_block, required: true

  # After that, whether it is open is up to the person: an update of the page
  # leaves it as it is.
  defp nav_group(assigns) do
    ~H"""
    <details
      id="nav-manage"
      class="nav-group"
      open={@open}
      phx-mounted={JS.ignore_attributes(["open"])}
    >
      <summary class="nav-item">
        <MastheadWeb.CoreComponents.icon name="hero-adjustments-horizontal" class="icon" />
        <span>{@label}</span>
        <MastheadWeb.CoreComponents.icon name="hero-chevron-down" class="icon nav-group-arrow" />
      </summary>
      <div class="nav-group-items">{render_slot(@inner_block)}</div>
    </details>
    """
  end

  attr :href, :string, required: true
  attr :label, :string, required: true
  attr :active, :boolean, default: false
  attr :badge, :integer, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  defp nav_link(assigns) do
    ~H"""
    <.link
      navigate={@href}
      class={"nav-item" <> if(@active, do: " active", else: "")}
      phx-click={close_nav()}
      {@rest}
    >
      {render_slot(@inner_block)}
      <span>{@label}</span>
      <span
        :if={@badge && @badge > 0}
        id="checklist-badge"
        phx-hook="BadgePulse"
        class="nav-badge"
        phx-no-format
      >{@badge}</span>
    </.link>
    """
  end

  attr :href, :string, required: true
  attr :label, :string, required: true
  slot :inner_block, required: true

  defp external_link(assigns) do
    ~H"""
    <a
      class="nav-item nav-external"
      href={@href}
      target="_blank"
      rel="noopener"
      phx-click={close_nav()}
    >
      {render_slot(@inner_block)}
      <span>{@label}</span> <.external_mark />
    </a>
    """
  end

  # Collapses the mobile sidebar drawer. The class is toggled on the shell so
  # CSS can drive both the drawer transform and the backdrop. On desktop the
  # class is inert (the sidebar is a static column), so this is a no-op there.
  defp close_nav, do: JS.remove_class("nav-open", to: "#admin-shell")

  attr :action, :map, required: true
  attr :dismissible, :boolean, default: true

  @doc """
  Renders a single action as a light-yellow card: an optional dismiss cross
  on the left, the title (from the action registry) and message, and a button
  linking to its path when set. When `dismissible` is true the enclosing
  LiveView must handle the `"dismiss_action"` event (carrying `phx-value-key`).
  """
  def action_card(assigns) do
    ~H"""
    <div class="action-card">
      <button
        :if={@dismissible}
        type="button"
        class="action-card-dismiss"
        phx-click="dismiss_action"
        phx-value-key={@action.key}
        aria-label="Dismiss this action"
        title="Dismiss this action"
      >
        &times;
      </button>
      <div class="action-card-body">
        <h3 class="action-card-title">{Actions.title(@action)}</h3>
        <p class="action-card-message">{@action.message}</p>
      </div>
      <.link :if={@action.path} {action_link(@action.path)} class="btn btn-primary btn-sm">
        {Actions.cta(@action) || "Open"}
      </.link>
    </div>
    """
  end

  defp action_link("/" <> _ = path), do: [navigate: path]
  defp action_link(url), do: [href: url, target: "_blank", rel: "noopener noreferrer"]

  attr :rest, :global
  attr :variant, :string, default: "primary"
  slot :inner_block, required: true

  def button(assigns) do
    ~H"""
    <button class={"btn btn-" <> @variant} {@rest}>{render_slot(@inner_block)}</button>
    """
  end

  attr :at, :any, default: nil, doc: "a DateTime to render as a relative 'time ago' label"

  @doc """
  Renders a timestamp as a relative label (e.g. "a day ago") with the exact
  date and time shown in a custom hover tooltip (see `.rel-time` in app.css).
  The tooltip is server-rendered in UTC as a no-JS fallback; app.js rewrites
  it to the viewer's local timezone on hover. Renders nothing when `at` is nil.
  """
  def relative_time(assigns) do
    ~H"""
    <time
      :if={@at}
      class="rel-time"
      datetime={DateTime.to_iso8601(@at)}
      data-tooltip={Calendar.strftime(@at, "%b %-d, %Y at %-I:%M %p UTC")}
    >
      {relative_label(@at)}
    </time>
    """
  end

  # Coarse "time ago" phrasing in the style of moment.js's fromNow. Computed at
  # render time; it doesn't tick live, which is fine for list timestamps.
  defp relative_label(at) do
    diff = DateTime.diff(DateTime.utc_now(), at, :second)

    cond do
      diff < 0 -> "just now"
      diff < 45 -> "a few seconds ago"
      true -> diff |> relative_unit() |> relative_phrase()
    end
  end

  defp relative_unit(s) when s < 90, do: {1, "minute"}
  defp relative_unit(s) when s < 2_700, do: {div(s, 60), "minute"}
  defp relative_unit(s) when s < 5_400, do: {1, "hour"}
  defp relative_unit(s) when s < 79_200, do: {div(s, 3_600), "hour"}
  defp relative_unit(s) when s < 129_600, do: {1, "day"}
  defp relative_unit(s) when s < 2_246_400, do: {div(s, 86_400), "day"}
  defp relative_unit(s) when s < 3_974_400, do: {1, "month"}
  defp relative_unit(s) when s < 27_648_000, do: {round(s / 2_629_800), "month"}
  defp relative_unit(s) when s < 47_347_200, do: {1, "year"}
  defp relative_unit(s), do: {round(s / 31_557_600), "year"}

  defp relative_phrase({1, "hour"}), do: "an hour ago"
  defp relative_phrase({1, unit}), do: "a #{unit} ago"
  defp relative_phrase({n, unit}), do: "#{n} #{unit}s ago"

  @doc """
  Filter + search toolbar for the admin overview tables (users / sites /
  themes). Renders a row of filter buttons — highlighting the active one —
  and a search box. The caller owns the state; this only emits events:

  * clicking a filter button sends `"switch_filter"` with `scope` + `filter`
  * typing in the search box sends `"search_list"` (debounced) with
    `scope` + `query`

  The search input carries `data-shortcut="search"`, which is what
  `app.js` focuses on Cmd/Ctrl+F instead of opening the browser's find bar.

  `scope` identifies which list the events belong to so a single pair of
  handlers can serve all three tabs.
  """
  attr :scope, :atom, required: true, doc: ":users | :sites | :themes | :posts | :uploads"
  attr :filter, :any, required: true, doc: "the currently active filter value (atom or string)"
  attr :options, :list, required: true, doc: ~s(list of `{value, label}` filter buttons)
  attr :search, :string, default: "", doc: "the current search term"
  attr :placeholder, :string, default: "Search…"
  attr :limit, :integer, required: true, doc: "the row cap applied to the list"
  attr :truncated?, :boolean, default: false, doc: "true when the list hit the cap"
  attr :total, :integer, default: nil, doc: "total rows matching the filter + search"
  attr :sort, :any, default: nil, doc: "the active sort; see `sort_menu/1`"
  attr :sorts, :list, default: [], doc: "the ways to sort, or none for no menu"
  slot :controls, doc: "extra controls shown beside the search box"

  def list_toolbar(assigns) do
    ~H"""
    <div class="admin-toolbar">
      <div class="admin-toolbar-row">
        <div class="admin-filters">
          <button
            :for={{value, label} <- @options}
            type="button"
            class={["btn btn-sm", @filter == value && "btn-primary"]}
            phx-click="switch_filter"
            phx-value-scope={@scope}
            phx-value-filter={value}
          >
            {label}
          </button>
        </div>
        <div class="admin-toolbar-controls">
          {render_slot(@controls)}
          <.sort_menu :if={@sorts != []} scope={@scope} sort={@sort} sorts={@sorts} />
          <form phx-change="search_list" phx-submit="search_list" class="admin-search">
            <input type="hidden" name="scope" value={@scope} />
            <input
              type="search"
              name="query"
              value={@search}
              placeholder={@placeholder}
              aria-label={@placeholder}
              phx-debounce="300"
              autocomplete="off"
              data-shortcut="search"
            />
          </form>
        </div>
      </div>
      <div :if={@truncated?} class="admin-toolbar-hint">
        <span>Showing the first {@limit}. Refine with search or a filter to find more.</span>
        <span :if={@total}>{@total} total</span>
      </div>
    </div>
    """
  end

  attr :scope, :atom, required: true
  attr :sort, :any, required: true, doc: "the active `{field, direction}`, or nil for the first"

  attr :sorts, :list,
    required: true,
    doc: "`{label, {field, direction} | nil}`, the usual one first"

  # Sends `"sort_list"` with `scope` and `sort`, which `pick_sort/2` reads.
  defp sort_menu(assigns) do
    ~H"""
    <form id={"sort-#{@scope}"} phx-change="sort_list" class="visibility-filter">
      <input type="hidden" name="scope" value={@scope} />
      <select name="sort" aria-label="Sort by">
        <option
          :for={{{label, sort}, index} <- Enum.with_index(@sorts)}
          value={index}
          selected={sort == @sort}
        >
          {label}
        </option>
      </select>
    </form>
    """
  end

  @doc "The sort chosen in the menu of `sorts`, from its number as the browser sends it."
  def pick_sort(sorts, index) do
    case Integer.parse(index) do
      {index, ""} when index >= 0 -> sorts |> Enum.at(index, {nil, nil}) |> elem(1)
      _ -> nil
    end
  end

  attr :site, :map, required: true
  attr :key, :string, required: true, doc: "the module this page is about"

  @doc """
  Says so when the site's theme has no place for a module that is on. That can't be chosen,
  but it can come about: a payment that comes through after the theme was changed.
  """
  def theme_notice(assigns) do
    ~H"""
    <p :if={not Support.supports_module?(@site, @key)} class="module-notice">
      Your theme doesn't support {Modules.get(@key).name}, so visitors don't see it.
      <.link navigate={~p"/#{@site.slug}/theme?#{[module: @key]}"}>Choose a theme that does</.link>
    </p>
    """
  end

  attr :theme, :map, required: true

  @doc "Which modules a theme supports, in small print."
  def theme_modules(assigns) do
    assigns = assign(assigns, :modules, supported_modules(assigns.theme))

    ~H"""
    <span :if={@modules != []} class="theme-modules">Works with {Support.names(@modules)}</span>
    """
  end

  defp supported_modules(theme) do
    keys = if Modules.enabled?(), do: Support.supported(theme), else: []
    Enum.filter(Modules.catalogue(), &(&1.key in keys))
  end

  @doc "The modules to filter themes on, as `{name, key}`; none while the feature is off."
  def module_filters do
    if Modules.enabled?(),
      do:
        for(
          module <- Modules.catalogue(),
          module.key in Support.keys(),
          do: {module.name, module.key}
        ),
      else: []
  end

  @doc "The module a `?module=` in the address names, or nil."
  def module_filter(params), do: Enum.find(Support.keys(), &(&1 == params["module"]))

  @doc "The themes that support module `key`; all of them without one."
  def with_module(themes, nil), do: themes
  def with_module(themes, key), do: Enum.filter(themes, &Support.supports?(&1, [key]))

  attr :id, :string, default: nil
  attr :class, :any, default: nil
  slot :inner_block, required: true

  @doc "A list of things, as `row/1`s in one box."
  def rows(assigns) do
    ~H"""
    <ul id={@id} class={["rows", @class]}>{render_slot(@inner_block)}</ul>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :navigate, :string, default: nil, doc: "where the whole row leads"
  attr :class, :any, default: nil
  attr :icon, :string, default: nil, doc: "for a tile where there is no picture"
  slot :media, doc: "a small picture before the text"
  slot :badge, doc: "beside the title"
  slot :inner_block, doc: "the details under the title"
  slot :meta, doc: "at the right: status, date, amount"
  slot :menu, doc: "what one can do with it, as the items of a `row_menu/1`"

  @doc "One thing in a list."
  def row(assigns) do
    ~H"""
    <li id={@id} class={["row", @class]}>
      <div :if={@media != []} class="row-media">{render_slot(@media)}</div>
      <.tile :if={@media == [] and @icon != nil} icon={@icon} />
      <div class="row-text">
        <.link :if={@navigate} navigate={@navigate} class="row-title">{@title}</.link>
        <span :if={@navigate == nil} class="row-title">{@title}</span>
        {render_slot(@badge)}
        <div :if={@inner_block != []} class="row-sub">{render_slot(@inner_block)}</div>
      </div>
      <div :if={@meta != []} class="row-meta">{render_slot(@meta)}</div>
      <.row_menu :if={@menu != []} id={"#{@id}-menu"} label={"Actions for #{@title}"}>
        {render_slot(@menu)}
      </.row_menu>
    </li>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  slot :inner_block, required: true

  @doc "The ⋯ button of a row and its menu. The browser opens and closes it; app.js closes it after a choice."
  def row_menu(assigns) do
    ~H"""
    <details
      id={@id}
      class="row-menu"
      phx-mounted={JS.ignore_attributes(["open"])}
      phx-click-away={JS.remove_attribute("open")}
      phx-window-keydown={JS.remove_attribute("open")}
      phx-key="Escape"
    >
      <summary class="row-menu-trigger" aria-label={@label}>
        <MastheadWeb.CoreComponents.icon name="hero-ellipsis-horizontal" class="size-5" />
      </summary>
      <div class="row-menu-panel">{render_slot(@inner_block)}</div>
    </details>
    """
  end

  @doc """
  Renders the Markdown / HTML format picker as a pair of cards.

  * `selected` — `"markdown"` or `"html"` to mark a card as active, or `nil` for none
  * `locked`   — when true, cards are non-interactive (no `phx-click`) and
                 the un-selected card is disabled. Used on edit pages where
                 format is fixed at creation.
  * `allow_theme` — when true, shows a third "Theme page" card (pages only;
                 requires the active theme to expose page templates).
  """
  attr :selected, :string, default: nil
  attr :locked, :boolean, default: false
  attr :allow_theme, :boolean, default: false
  attr :template, :string, default: nil
  attr :page_templates, :list, default: []

  def format_cards(assigns) do
    ~H"""
    <div class="format-cards">
      <button
        type="button"
        phx-click={!@locked && "choose_format"}
        phx-value-format="markdown"
        disabled={@locked && @selected != "markdown"}
        class={card_classes("markdown", @selected, @locked)}
      >
        <div class="format-icon">
          <svg
            xmlns="http://www.w3.org/2000/svg"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            stroke-width="1.5"
          >
            <rect x="3" y="6" width="18" height="12" rx="2" />
            <path d="M7 14V10l2.5 3L12 10v4" stroke-linecap="round" stroke-linejoin="round" />
            <path d="M16 10v4M14.5 12.5L16 14l1.5-1.5" stroke-linecap="round" stroke-linejoin="round" />
          </svg>
        </div>
        <h3>Markdown</h3>
        <p>Plain text with simple formatting. Headings, lists, links, code, images.</p>
        <span class="format-pill">Recommended</span>
      </button>

      <button
        type="button"
        phx-click={!@locked && "choose_format"}
        phx-value-format="html"
        disabled={@locked && @selected != "html"}
        class={card_classes("html", @selected, @locked)}
      >
        <div class="format-icon">
          <svg
            xmlns="http://www.w3.org/2000/svg"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            stroke-width="1.5"
          >
            <polyline points="16 18 22 12 16 6" stroke-linecap="round" stroke-linejoin="round" />
            <polyline points="8 6 2 12 8 18" stroke-linecap="round" stroke-linejoin="round" />
          </svg>
        </div>
        <h3>HTML</h3>
        <p>
          Raw HTML with Liquid tokens and logic for full control. Nothing is stripped — scripts and embeds run.
        </p>
        <span class="format-pill format-pill-muted">Advanced</span>
      </button>

      <div
        :if={@allow_theme}
        phx-click={!@locked && "choose_format"}
        phx-value-format="theme"
        role="button"
        tabindex="0"
        class={card_classes("theme", @selected, @locked)}
      >
        <div class="format-icon">
          <svg
            xmlns="http://www.w3.org/2000/svg"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            stroke-width="1.5"
          >
            <rect x="3" y="4" width="18" height="16" rx="2" />
            <path stroke-linecap="round" stroke-linejoin="round" d="M3 9h18M8 9v11" />
          </svg>
        </div>
        <h3>Theme page</h3>
        <p>
          A ready-made layout from your theme (e.g. a blog index or landing page). You set its options, not its body.
        </p>
        <form phx-change="choose_template" class="format-card-select" onsubmit="return false">
          <label>
            <span class="sr-only">Page template</span>
            <select name="template" disabled={@locked}>
              <option value="" disabled selected={@selected != "theme" or @template in [nil, ""]}>
                Choose a template…
              </option>
              <option :for={t <- @page_templates} value={t.name} selected={@template == t.name}>
                {t.label}
              </option>
            </select>
          </label>
        </form>
      </div>
    </div>
    """
  end

  defp card_classes(key, selected, locked) do
    [
      "format-card",
      selected == key && "format-card-selected",
      locked && selected != key && "format-card-disabled"
    ]
  end

  @doc """
  Normalises `rows` (maps with `:date` plus the `primary` and `secondary`
  series keys) to percentage bar heights for `bar_chart/1`. The scale tops
  out at the larger series' maximum.
  """
  def bar_chart_data(rows, primary, secondary) do
    top = rows |> Enum.flat_map(&[&1[primary], &1[secondary]]) |> Enum.max(fn -> 0 end) |> max(1)

    bars =
      Enum.map(rows, fn row ->
        %{
          date: row.date,
          primary: row[primary],
          secondary: row[secondary],
          primary_height: Float.round(row[primary] / top * 100, 1),
          secondary_height: Float.round(row[secondary] / top * 100, 1)
        }
      end)

    %{top: top, bars: bars}
  end

  attr :chart, :map,
    required: true,
    doc: "`bar_chart_data/3` output; `top: nil` blanks the scale (locked preview)"

  attr :nouns, :list, required: true, doc: ~s(singular series nouns, e.g. `["view", "visitor"]`)
  attr :patch, :any, default: nil, doc: "`date -> path`; makes each bar a patch link"
  attr :selected, :any, default: nil, doc: "the highlighted bar's date"
  attr :weekly, :boolean, default: false, doc: "bars are weeks starting on `date`"

  @doc """
  Daily (or weekly) bar chart of two overlaid series: `primary` as a wide pale
  bar, `secondary` as a narrow solid one in front of it. Pure CSS; each bar
  shows a tooltip on hover/focus.
  """
  def bar_chart(assigns) do
    ~H"""
    <figure class="stats-chart">
      <div class="stats-plot">
        <div class="stats-scale" aria-hidden="true">
          <span>{@chart.top || "—"}</span>
          <span>0</span>
        </div>
        <div class="stats-days">
          <.link
            :for={bar <- @chart.bars}
            :if={@patch}
            patch={@patch.(bar.date)}
            class={["stats-day", bar.date == @selected && "selected"]}
            aria-label={bar_text(bar, @nouns, @weekly)}
          >
            <.bar_body bar={bar} nouns={@nouns} weekly={@weekly} />
          </.link>
          <div
            :for={bar <- @chart.bars}
            :if={!@patch}
            class="stats-day"
            tabindex="0"
            aria-label={bar_text(bar, @nouns, @weekly)}
          >
            <.bar_body bar={bar} nouns={@nouns} weekly={@weekly} />
          </div>
        </div>
      </div>
      <figcaption>
        <span>{bar_label(hd(@chart.bars).date, @weekly)}</span>
        <span class="stats-legend">
          <span class="stats-key stats-key-primary"></span>
          {series_name(Enum.at(@nouns, 0))}
          <span class="stats-key stats-key-secondary"></span>
          {series_name(Enum.at(@nouns, 1))}
        </span>
        <span>{bar_label(List.last(@chart.bars).date, @weekly)}</span>
      </figcaption>
    </figure>
    """
  end

  defp bar_body(assigns) do
    ~H"""
    <span class="stats-bar stats-bar-primary" style={"height: #{@bar.primary_height}%"}></span>
    <span class="stats-bar stats-bar-secondary" style={"height: #{@bar.secondary_height}%"}></span>
    <span class="stats-tip">
      <strong>{bar_label(@bar.date, @weekly)}</strong>
      <span>{count_noun(@bar.primary, Enum.at(@nouns, 0))}</span>
      <span>{count_noun(@bar.secondary, Enum.at(@nouns, 1))}</span>
    </span>
    """
  end

  defp bar_text(bar, [primary, secondary], weekly) do
    "#{bar_label(bar.date, weekly)}: #{count_noun(bar.primary, primary)}, " <>
      count_noun(bar.secondary, secondary)
  end

  defp bar_label(date, true), do: Calendar.strftime(date, "Week of %-d %b %Y")
  defp bar_label(date, false), do: Calendar.strftime(date, "%-d %b")

  defp series_name(noun), do: String.capitalize(noun) <> "s"

  defp count_noun(1, noun), do: "1 #{noun}"
  defp count_noun(count, noun), do: "#{count} #{noun}s"

  @doc "Human-readable byte count: `512 B`, `3.4 KB`, `12.5 MB`, `1.0 GB`."
  def format_bytes(b) when b < 1024, do: "#{b} B"
  def format_bytes(b) when b < 1024 * 1024, do: "#{Float.round(b / 1024, 1)} KB"
  def format_bytes(b) when b < 1024 * 1024 * 1024, do: "#{Float.round(b / 1024 / 1024, 1)} MB"
  def format_bytes(b), do: "#{Float.round(b / 1024 / 1024 / 1024, 1)} GB"

  @doc "Flash text for an upload rejected because the site's storage is full."
  def storage_full_message(site) do
    "Not enough storage: this site uses #{format_bytes(Masthead.Uploads.storage_used(site.id))} " <>
      "of #{format_bytes(Masthead.Uploads.storage_limit(site))}."
  end

  attr :used, :integer, required: true
  attr :limit, :integer, required: true
  attr :compact, :boolean, default: false

  @doc "The site's upload storage use as a labelled bar."
  def storage_meter(assigns) do
    assigns = assign(assigns, :percent, min(100, round(assigns.used / assigns.limit * 100)))

    ~H"""
    <div
      class={["storage-meter", @compact && "storage-meter-compact", storage_level(@percent)]}
      tabindex={@compact && "0"}
    >
      <div :if={not @compact} class="storage-meter-label">
        <span>Storage</span>
        <span>{format_bytes(@used)} of {format_bytes(@limit)} used</span>
      </div>
      <div
        class="storage-meter-track"
        role="progressbar"
        aria-valuemin="0"
        aria-valuemax="100"
        aria-valuenow={@percent}
      >
        <div class="storage-meter-fill" style={"width: #{@percent}%"}></div>
      </div>
      <span :if={@compact} class="storage-meter-tip" role="tooltip">
        <strong>Storage</strong>
        <span>{format_bytes(@used)} of {format_bytes(@limit)} used</span>
      </span>
    </div>
    """
  end

  defp storage_level(percent) when percent >= 100, do: "storage-full"
  defp storage_level(percent) when percent >= 90, do: "storage-high"
  defp storage_level(_percent), do: nil

  attr :upload, :map, required: true
  attr :dialog, :string, required: true, doc: "DOM id of the `CompressDialog` to open."

  @doc "A warning badge on a large image that opens the compress dialog."
  def size_warning(assigns) do
    ~H"""
    <button
      :if={Masthead.Uploads.too_large?(@upload)}
      type="button"
      class="pill pill-warn size-warning"
      aria-label={"#{@upload.filename} is very large for the web"}
      phx-click={JS.push("open", target: "##{@dialog}", value: %{id: @upload.id})}
    >
      Heavy
    </button>
    """
  end

  attr :changeset, :map, required: true
  attr :show, :boolean, default: false

  def error_list(assigns) do
    ~H"""
    <ul :if={@show and @changeset.errors != []} class="errors">
      <li :for={{field, {msg, _}} <- @changeset.errors}>{field}: {msg}</li>
    </ul>
    """
  end

  @doc """
  Right-hand control rail for the content editor (post & page forms).

  Sits beside the body editor on the content step and holds the save,
  publishing, and delete controls. The save buttons submit the body form
  via `form="content-form"`; the publish/delete buttons emit the
  `"toggle_publish"` and `"delete"` events handled by the parent LiveView.
  """
  attr :editing, :boolean, required: true
  attr :published, :boolean, default: false
  attr :entity, :string, required: true, doc: ~s(noun for labels, e.g. "post" or "page")
  attr :site, :map, default: nil

  attr :view_path, :string,
    default: nil,
    doc: ~s(public path of the record, e.g. "/posts/my-slug")

  attr :format, :string, default: "markdown", doc: ~s("markdown" | "html" | "theme")
  attr :tools, :boolean, default: true, doc: "show the editor Tools card (Insert / Format)"

  def content_sidebar(assigns) do
    ~H"""
    <aside class="content-sidebar">
      <%= if @editing do %>
        <div class="sidebar-card">
          <h3 class="sidebar-card-title">Manage</h3>
          <button
            type="submit"
            form="content-form"
            class="btn btn-primary btn-block"
            data-shortcut="save"
          >
            Save changes
          </button>
          <button type="button" phx-click="toggle_publish" class="btn btn-block">
            {if @published, do: "Unpublish", else: "Publish"}
          </button>
          <a
            :if={@published}
            href={Masthead.Sites.public_url(@site) <> @view_path}
            target="_blank"
            rel="noopener"
            class="btn btn-block"
          >
            <.icon_external /> View {@entity}
          </a>
          <button
            :if={not @published}
            type="button"
            class="btn btn-block"
            disabled
            title={"Publish this " <> @entity <> " to view it live"}
          >
            <.icon_external /> View {@entity}
          </button>
        </div>
      <% else %>
        <div class="sidebar-card">
          <h3 class="sidebar-card-title">Manage</h3>
          <button
            type="submit"
            form="content-form"
            name="action"
            value="publish"
            class="btn btn-primary btn-block"
            data-shortcut="publish"
          >
            Save &amp; publish
          </button>
          <button
            type="submit"
            form="content-form"
            name="action"
            value="draft"
            class="btn btn-block"
            data-shortcut="save"
          >
            Save as draft
          </button>
        </div>
      <% end %>

      <div :if={@tools} class="sidebar-card">
        <h3 class="sidebar-card-title">Tools</h3>
        <button
          type="button"
          class="btn btn-block"
          phx-click="open"
          phx-target={"#" <> @entity <> "-file-picker"}
        >
          <.icon_image /> Insert image
        </button>
        <button
          :if={@format == "html"}
          type="button"
          class="btn btn-block"
          phx-click="format_body"
        >
          <.icon_format /> Format
        </button>
      </div>

      <div :if={@editing} class="sidebar-card sidebar-card-danger">
        <h3 class="sidebar-card-title">Danger zone</h3>
        <button
          type="button"
          phx-click="delete"
          data-confirm={"Delete this " <> @entity <> "? This can't be undone."}
          class="btn btn-danger btn-block"
        >
          Delete {@entity}
        </button>
      </div>

      <.live_component
        module={MastheadWeb.AdminLive.FilePicker}
        id={@entity <> "-file-picker"}
        site={@site}
        accept={~w(.png .jpg .jpeg .gif .webp .svg)}
        images_only
        title="Insert image"
      />
    </aside>
    """
  end

  defp icon_format(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M17.25 6.75 22.5 12l-5.25 5.25m-10.5 0L1.5 12l5.25-5.25m7.5-3-4.5 16.5"
      />
    </svg>
    """
  end

  @doc """
  Read-only publish-state badge for the editor header. Mirrors the pill
  shape of a button, but only reports state — the actual publish/unpublish
  action lives in the content sidebar's "Manage" card.
  """
  attr :published, :boolean, required: true

  def publish_status(assigns) do
    ~H"""
    <span class={"publish-status " <> if(@published, do: "is-published", else: "is-draft")}>
      {if @published, do: "Published", else: "Draft"}
    </span>
    """
  end

  attr :user, :map, required: true
  attr :class, :string, default: "user-avatar"
  attr :rest, :global
  slot :inner_block

  @doc """
  A user's picture when they've uploaded one, otherwise the first letter of
  their display name. Takes any map carrying `display_name`/`avatar_path` —
  a `%User{}` or a Presence meta.
  """
  def user_avatar(assigns) do
    assigns = assign(assigns, :url, Accounts.avatar_url(assigns.user))

    ~H"""
    <span class={@class} {@rest}>
      <img :if={@url} src={@url} alt="" class="avatar-image" />
      <span :if={is_nil(@url)} class="avatar-initial">{user_initial(@user)}</span>
      {render_slot(@inner_block)}
    </span>
    """
  end

  defp user_initial(%{display_name: name}) when is_binary(name) do
    name |> String.first() |> String.upcase()
  end

  defp user_initial(_), do: "?"

  attr :users, :list, required: true

  # Overlapping avatars of who else is viewing, shown right after the page
  # title. Each avatar names the member in a popover on hover. Fed by
  # `@present_users` (Presence), which the `:load_site` hook keeps current.
  defp presence_cluster(assigns) do
    ~H"""
    <div class="presence-cluster" aria-label="Also viewing" phx-no-format>
      <.user_avatar :for={u <- @users} user={u} class="presence-avatar" tabindex="0">
        <span class="presence-popover" role="tooltip">{u.display_name}</span>
      </.user_avatar>
    </div>
    """
  end

  @doc """
  What a site's chip says: its license, unless the site is offline — an
  owner who took their site down cares about that before the plan.
  """
  def site_chip_label(%{disabled_at: nil} = site), do: Masthead.Licenses.label(site)
  def site_chip_label(_site), do: "Offline"

  @doc "Pill class matching `site_chip_label/1`."
  def site_chip_class(%{disabled_at: nil} = site), do: Masthead.Licenses.pill_class(site)
  def site_chip_class(_site), do: "pill-danger"

  defp sidebar_pill_class(%{disabled_at: nil} = site) do
    Masthead.Licenses.paid?(site) && "sidebar-pill-paid"
  end

  defp sidebar_pill_class(_site), do: "sidebar-pill-offline"

  # ---- Icons (heroicons outline, inlined) ----

  defp icon_chart(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M3 13.125C3 12.504 3.504 12 4.125 12h2.25c.621 0 1.125.504 1.125 1.125v6.75C7.5 20.496 6.996 21 6.375 21h-2.25A1.125 1.125 0 0 1 3 19.875v-6.75ZM9.75 8.625c0-.621.504-1.125 1.125-1.125h2.25c.621 0 1.125.504 1.125 1.125v11.25c0 .621-.504 1.125-1.125 1.125h-2.25a1.125 1.125 0 0 1-1.125-1.125V8.625ZM16.5 4.125c0-.621.504-1.125 1.125-1.125h2.25C20.496 3 21 3.504 21 4.125v15.75c0 .621-.504 1.125-1.125 1.125h-2.25a1.125 1.125 0 0 1-1.125-1.125V4.125Z"
      />
    </svg>
    """
  end

  defp icon_home(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M2.25 12 12 2.25 21.75 12M4.5 9.75v9.75A1.5 1.5 0 0 0 6 21h3.75v-6h4.5v6H18a1.5 1.5 0 0 0 1.5-1.5V9.75"
      />
    </svg>
    """
  end

  defp icon_doc(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M16.862 4.487 18.549 2.8a2.121 2.121 0 1 1 3 3L19.862 7.487m-3-3L6.34 15.013a4.5 4.5 0 0 0-1.13 1.897l-.943 3.18 3.18-.943a4.5 4.5 0 0 0 1.897-1.13L19.862 7.487m-3-3 3 3"
      />
    </svg>
    """
  end

  defp icon_page(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M19.5 14.25v-2.625a3.375 3.375 0 0 0-3.375-3.375h-1.5A1.125 1.125 0 0 1 13.5 7.125v-1.5a3.375 3.375 0 0 0-3.375-3.375H8.25m2.25 0H5.625c-.621 0-1.125.504-1.125 1.125v17.25c0 .621.504 1.125 1.125 1.125h12.75c.621 0 1.125-.504 1.125-1.125V11.25a9 9 0 0 0-9-9Z"
      />
    </svg>
    """
  end

  defp icon_image(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="m2.25 15.75 5.159-5.159a2.25 2.25 0 0 1 3.182 0l5.159 5.159m-1.5-1.5 1.409-1.409a2.25 2.25 0 0 1 3.182 0l2.909 2.909m-18 3.75h16.5a1.5 1.5 0 0 0 1.5-1.5V6a1.5 1.5 0 0 0-1.5-1.5H3.75A1.5 1.5 0 0 0 2.25 6v12a1.5 1.5 0 0 0 1.5 1.5Zm10.5-11.25h.008v.008h-.008V8.25Zm.375 0a.375.375 0 1 1-.75 0 .375.375 0 0 1 .75 0Z"
      />
    </svg>
    """
  end

  defp icon_cog(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M9.594 3.94c.09-.542.56-.94 1.11-.94h2.593c.55 0 1.02.398 1.11.94l.213 1.281c.063.374.313.686.645.87.074.04.147.083.22.127.325.196.72.257 1.075.124l1.217-.456a1.125 1.125 0 0 1 1.37.49l1.296 2.247a1.125 1.125 0 0 1-.26 1.431l-1.003.827c-.293.241-.438.613-.43.992a7.723 7.723 0 0 1 0 .255c-.008.378.137.75.43.991l1.004.827c.424.35.534.955.26 1.43l-1.298 2.247a1.125 1.125 0 0 1-1.369.491l-1.217-.456c-.355-.133-.75-.072-1.076.124a6.47 6.47 0 0 1-.22.128c-.331.183-.581.495-.644.869l-.213 1.281c-.09.543-.56.94-1.11.94h-2.594c-.55 0-1.019-.398-1.11-.94l-.213-1.281c-.062-.374-.312-.686-.644-.87a6.52 6.52 0 0 1-.22-.127c-.325-.196-.72-.257-1.076-.124l-1.217.456a1.125 1.125 0 0 1-1.369-.49l-1.297-2.247a1.125 1.125 0 0 1 .26-1.431l1.004-.827c.292-.24.437-.613.43-.991a6.932 6.932 0 0 1 0-.255c.007-.38-.138-.751-.43-.992l-1.004-.827a1.125 1.125 0 0 1-.26-1.43l1.297-2.247a1.125 1.125 0 0 1 1.37-.491l1.216.456c.356.133.751.072 1.076-.124.072-.044.146-.087.22-.128.332-.183.582-.495.644-.869l.214-1.28Z"
      />
      <path stroke-linecap="round" stroke-linejoin="round" d="M15 12a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z" />
    </svg>
    """
  end

  defp icon_users(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M18 18.72a9.094 9.094 0 0 0 3.741-.479 3 3 0 0 0-4.682-2.72m.94 3.198.001.031c0 .225-.012.447-.037.666A11.944 11.944 0 0 1 12 21c-2.17 0-4.207-.576-5.963-1.584A6.062 6.062 0 0 1 6 18.719m12 0a5.971 5.971 0 0 0-.941-3.197m0 0A5.995 5.995 0 0 0 12 12.75a5.995 5.995 0 0 0-5.058 2.772m0 0a3 3 0 0 0-4.681 2.72 8.986 8.986 0 0 0 3.74.477m.94-3.197a5.971 5.971 0 0 0-.94 3.197M15 6.75a3 3 0 1 1-6 0 3 3 0 0 1 6 0Zm6 3a2.25 2.25 0 1 1-4.5 0 2.25 2.25 0 0 1 4.5 0Zm-13.5 0a2.25 2.25 0 1 1-4.5 0 2.25 2.25 0 0 1 4.5 0Z"
      />
    </svg>
    """
  end

  defp icon_external(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M13.5 6H5.25A2.25 2.25 0 0 0 3 8.25v10.5A2.25 2.25 0 0 0 5.25 21h10.5A2.25 2.25 0 0 0 18 18.75V10.5m-10.5 6L21 3m0 0h-5.25M21 3v5.25"
      />
    </svg>
    """
  end

  defp icon_book(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M12 6.042A8.967 8.967 0 0 0 6 3.75c-1.052 0-2.062.18-3 .512v14.25A8.987 8.987 0 0 1 6 18c2.305 0 4.408.867 6 2.292m0-14.25a8.966 8.966 0 0 1 6-2.292c1.052 0 2.062.18 3 .512v14.25A8.987 8.987 0 0 0 18 18a8.967 8.967 0 0 0-6 2.292m0-14.25v14.25"
      />
    </svg>
    """
  end

  defp icon_newspaper(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M12 7.5h1.5m-1.5 3h1.5m-7.5 3h7.5m-7.5 3h7.5m3-9h3.375c.621 0 1.125.504 1.125 1.125V18a2.25 2.25 0 0 1-2.25 2.25M16.5 7.5V18a2.25 2.25 0 0 0 2.25 2.25M16.5 7.5V4.875c0-.621-.504-1.125-1.125-1.125H4.125C3.504 3.75 3 4.254 3 4.875V18a2.25 2.25 0 0 0 2.25 2.25h13.5M6 7.5h3v3H6v-3Z"
      />
    </svg>
    """
  end

  defp icon_discord(assigns) do
    ~H"""
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor" class="icon">
      <path d="M20.317 4.3698a19.7913 19.7913 0 00-4.8851-1.5152.0741.0741 0 00-.0785.0371c-.211.3753-.4447.8648-.6083 1.2495-1.8447-.2762-3.68-.2762-5.4868 0-.1636-.3933-.4058-.8742-.6177-1.2495a.077.077 0 00-.0785-.037 19.7363 19.7363 0 00-4.8852 1.515.0699.0699 0 00-.0321.0277C.5334 9.0458-.319 13.5799.0992 18.0578a.0824.0824 0 00.0312.0561c2.0528 1.5076 4.0413 2.4228 5.9929 3.0294a.0777.0777 0 00.0842-.0276c.4616-.6304.8731-1.2952 1.226-1.9942a.076.076 0 00-.0416-.1057c-.6528-.2476-1.2743-.5495-1.8722-.8923a.077.077 0 01-.0076-.1277c.1258-.0943.2517-.1923.3718-.2914a.0743.0743 0 01.0776-.0105c3.9278 1.7933 8.18 1.7933 12.0614 0a.0739.0739 0 01.0785.0095c.1202.099.246.1981.3728.2924a.077.077 0 01-.0066.1276 12.2986 12.2986 0 01-1.873.8914.0766.0766 0 00-.0407.1067c.3604.698.7719 1.3628 1.225 1.9932a.076.076 0 00.0842.0286c1.961-.6067 3.9495-1.5219 6.0023-3.0294a.077.077 0 00.0313-.0552c.5004-5.177-.8382-9.6739-3.5485-13.6604a.061.061 0 00-.0312-.0286zM8.02 15.3312c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9555-2.4189 2.157-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.9555 2.4189-2.1569 2.4189zm7.9748 0c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9554-2.4189 2.1569-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.946 2.4189-2.1568 2.4189Z" />
    </svg>
    """
  end

  defp icon_grid(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M3.75 6A2.25 2.25 0 0 1 6 3.75h2.25A2.25 2.25 0 0 1 10.5 6v2.25a2.25 2.25 0 0 1-2.25 2.25H6a2.25 2.25 0 0 1-2.25-2.25V6ZM3.75 15.75A2.25 2.25 0 0 1 6 13.5h2.25a2.25 2.25 0 0 1 2.25 2.25V18a2.25 2.25 0 0 1-2.25 2.25H6A2.25 2.25 0 0 1 3.75 18v-2.25ZM13.5 6a2.25 2.25 0 0 1 2.25-2.25H18A2.25 2.25 0 0 1 20.25 6v2.25A2.25 2.25 0 0 1 18 10.5h-2.25a2.25 2.25 0 0 1-2.25-2.25V6ZM13.5 15.75a2.25 2.25 0 0 1 2.25-2.25H18a2.25 2.25 0 0 1 2.25 2.25V18A2.25 2.25 0 0 1 18 20.25h-2.25A2.25 2.25 0 0 1 13.5 18v-2.25Z"
      />
    </svg>
    """
  end

  defp icon_logout(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M15.75 9V5.25A2.25 2.25 0 0 0 13.5 3h-6a2.25 2.25 0 0 0-2.25 2.25v13.5A2.25 2.25 0 0 0 7.5 21h6a2.25 2.25 0 0 0 2.25-2.25V15m3 0 3-3m0 0-3-3m3 3H9"
      />
    </svg>
    """
  end

  defp icon_palette(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M9.53 16.122a3 3 0 0 0-5.78 1.128 2.25 2.25 0 0 1-2.4 2.245 4.5 4.5 0 0 0 8.4-2.245c0-.399-.078-.78-.22-1.128Zm0 0a15.998 15.998 0 0 0 3.388-1.62m-5.043-.025a15.994 15.994 0 0 1 1.622-3.395m3.42 3.42a15.995 15.995 0 0 0 4.764-4.648l3.876-5.814a1.151 1.151 0 0 0-1.597-1.597L14.146 6.32a15.996 15.996 0 0 0-4.649 4.763m3.42 3.42a6.776 6.776 0 0 0-3.42-3.42"
      />
    </svg>
    """
  end

  defp icon_shield(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M9 12.75 11.25 15 15 9.75m-3-7.036A11.959 11.959 0 0 1 3.598 6 11.99 11.99 0 0 0 3 9.749c0 5.592 3.824 10.29 9 11.623 5.176-1.332 9-6.03 9-11.622 0-1.31-.21-2.571-.598-3.751h-.152c-3.196 0-6.1-1.248-8.25-3.285Z"
      />
    </svg>
    """
  end

  defp icon_store(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M13.5 21v-7.5a.75.75 0 0 1 .75-.75h3a.75.75 0 0 1 .75.75V21m-4.5 0H2.36m11.14 0H18m0 0h3.64m-1.39 0V9.349M3.75 21V9.349m0 0a3.001 3.001 0 0 0 3.75-.615A2.993 2.993 0 0 0 9.75 9.75c.896 0 1.7-.393 2.25-1.016a2.993 2.993 0 0 0 2.25 1.016c.896 0 1.7-.393 2.25-1.016a3.001 3.001 0 0 0 3.75.614m-16.5 0a3.004 3.004 0 0 1-.621-4.72l1.189-1.19A1.5 1.5 0 0 1 5.378 3h13.243a1.5 1.5 0 0 1 1.06.44l1.19 1.189a3 3 0 0 1-.621 4.72M6.75 18h3.75a.75.75 0 0 0 .75-.75V13.5a.75.75 0 0 0-.75-.75H6.75a.75.75 0 0 0-.75.75v3.75c0 .414.336.75.75.75Z"
      />
    </svg>
    """
  end

  @doc """
  Paywall dialog offered wherever a licensed-only action is attempted, so a
  free site is never sent off the page it is working on to pay.

  The host LiveView needs an `upgrade_modal?` assign, a `plans` assign from
  `Masthead.Licenses.plans/0`, and `open_upgrade` / `close_upgrade` /
  `checkout` events.
  """
  attr :show, :boolean, required: true
  attr :plans, :list, required: true
  attr :feature, :string, required: true

  def upgrade_modal(assigns) do
    assigns = assign(assigns, :saving, Masthead.Licenses.yearly_saving())

    ~H"""
    <div :if={@show} class="dialog-backdrop" phx-window-keydown="close_upgrade" phx-key="Escape">
      <button
        type="button"
        phx-click="close_upgrade"
        class="dialog-close-overlay"
        aria-label="Close"
        tabindex="-1"
      >
      </button>
      <div class="dialog">
        <header class="dialog-header">
          <h2>Upgrade to use this functionality</h2>
          <button type="button" phx-click="close_upgrade" class="dialog-close" aria-label="Close">
            &times;
          </button>
        </header>

        <div class="upgrade-body">
          <p class="upgrade-lede">{@feature} needs a paid license for this site.</p>

          <div class="plan-grid">
            <button
              :for={{name, plan} <- @plans}
              type="button"
              phx-click="checkout"
              phx-value-plan={name}
              class={["plan-card", name == "yearly" && "plan-card-best"]}
            >
              <span class="plan-head">
                <span class="plan-name">{String.capitalize(name)}</span>
                <span :if={name == "yearly" && @saving} class="pill pill-ok">
                  Save {Masthead.Licenses.format(@saving)}
                </span>
              </span>
              <span class="plan-price">
                {Masthead.Licenses.format(plan.amount)}<span class="plan-per">/{plan.label}</span>
              </span>
              <span class="plan-note">Billed every {plan.label}. Cancel any time.</span>
            </button>
          </div>

          <p class="upgrade-foot">
            <.link href={~p"/pricing"} target="_blank" rel="noopener">
              See what's included
            </.link>
          </p>

          <footer class="dialog-footer">
            <button type="button" phx-click="close_upgrade" class="btn">Not now</button>
          </footer>
        </div>
      </div>
    </div>
    """
  end

  @doc "A theme card's cover: the first gallery image, or `nil`."
  def first_image(%{images: [image | _]}), do: image
  def first_image(_theme), do: nil

  # A tasteful Unsplash placeholder for themes with no preview images, picked
  # deterministically per theme so a card's art is stable across renders.
  @placeholder_photos ~w(
    photo-1508739773434-c26b3d09e071
    photo-1618005182384-a83a8bd57fbe
    photo-1550859492-d5da9d8e45f3
    photo-1557683316-973673baf926
    photo-1487017159836-4e23ece2e4cf
    photo-1541701494587-cb58502866ab
  )

  @doc "Stand-in cover art for a theme card with no preview images."
  def placeholder_image(%{id: id}) do
    photo = Enum.at(@placeholder_photos, rem(id, length(@placeholder_photos)))
    "https://images.unsplash.com/#{photo}?w=640&h=360&fit=crop&auto=format&q=60"
  end

  @doc """
  Marketplace status chip. Verified themes get the green "Verified" chip;
  everything else (community / unpublished) renders nothing.
  """
  attr :theme, :map, required: true

  def theme_badge(assigns) do
    ~H"""
    <span :if={@theme.verified} class="chip chip-verified">Verified</span>
    """
  end

  @doc "Camera — the affordance for replacing a picture in place."
  def camera_icon(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.7"
      stroke="currentColor"
      aria-hidden="true"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M6.827 6.175A2.31 2.31 0 0 1 5.186 7.23c-.38.054-.757.112-1.134.175C2.999 7.58 2.25 8.507 2.25 9.574V18a2.25 2.25 0 0 0 2.25 2.25h15A2.25 2.25 0 0 0 21.75 18V9.574c0-1.067-.75-1.994-1.802-2.169a47.865 47.865 0 0 0-1.134-.175 2.31 2.31 0 0 1-1.64-1.055l-.822-1.316a2.192 2.192 0 0 0-1.736-1.039 48.774 48.774 0 0 0-5.232 0 2.192 2.192 0 0 0-1.736 1.039l-.822 1.316Z"
      />
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M16.5 12.75a4.5 4.5 0 1 1-9 0 4.5 4.5 0 0 1 9 0Z"
      />
    </svg>
    """
  end

  @doc "Pencil — the edit affordance on cards and inline-editable sections."
  def pencil_icon(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.7"
      stroke="currentColor"
      aria-hidden="true"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="m16.862 4.487 1.687-1.688a1.875 1.875 0 1 1 2.652 2.652L10.582 16.07a4.5 4.5 0 0 1-1.897 1.13L6 18l.8-2.685a4.5 4.5 0 0 1 1.13-1.897l8.932-8.931Zm0 0L19.5 7.125"
      />
    </svg>
    """
  end

  @doc """
  Visibility chip for a theme. A private theme isn't a half-finished draft —
  it's a finished theme its author keeps for their own sites.
  """
  attr :theme, :map, required: true

  def theme_status(assigns) do
    ~H"""
    <span class={["chip", if(@theme.public, do: "chip-marketplace", else: "chip-private")]}>
      {if @theme.public, do: "Public", else: "Private"}
    </span>
    """
  end

  defp icon_check(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.5"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M9 12.75 11.25 15 15 9.75M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0Z"
      />
    </svg>
    """
  end

  defp icon_menu(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.75"
      stroke="currentColor"
      class="icon"
    >
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        d="M3.75 6.75h16.5M3.75 12h16.5M3.75 17.25h16.5"
      />
    </svg>
    """
  end

  defp icon_close(assigns) do
    ~H"""
    <svg
      xmlns="http://www.w3.org/2000/svg"
      fill="none"
      viewBox="0 0 24 24"
      stroke-width="1.75"
      stroke="currentColor"
      class="icon"
    >
      <path stroke-linecap="round" stroke-linejoin="round" d="M6 18 18 6M6 6l12 12" />
    </svg>
    """
  end
end
