defmodule MastheadWeb.AdminLive.ModuleNav do
  @moduledoc """
  The sidebar's items for the modules a site has. A component of its own, so that the site's modules are read when a
  page opens and not again on every change to it.
  """
  use MastheadWeb, :live_component

  alias Masthead.{Modules, Orders}

  # Where a module lives in the admin, by key; `path` is also the sidebar's `active`.
  @pages %{
    "forms" => %{path: :forms, icon: "hero-inbox", label: "Forms"},
    "products" => %{path: :products, icon: "hero-shopping-bag", label: "Products"},
    "ecommerce" => %{path: :orders, icon: "hero-credit-card", label: "Orders"},
    "bookings" => %{path: :bookings, icon: "hero-calendar-days", label: "Bookings"}
  }

  @impl true
  def update(%{reload: true}, socket),
    do: {:ok, assign_modules(socket, socket.assigns.site)}

  def update(%{site: site, active: active}, socket) do
    socket = assign(socket, active: active)

    {:ok,
     if(socket.assigns[:site] == site,
       do: socket,
       else: assign_modules(socket, site)
     )}
  end

  defp assign_modules(socket, site) do
    modules = Modules.list_on(site)
    shop? = Enum.any?(modules, &(&1.key == "ecommerce"))
    badges = if shop?, do: %{"ecommerce" => Orders.count(site.id, :open)}, else: %{}
    assign(socket, site: site, modules: modules, badges: badges)
  end

  @doc "Reads the modules again, for a page that hears they changed."
  def reload, do: send_update(__MODULE__, id: "module-nav", reload: true)

  @doc "The admin page of a module that has one."
  def page_path(site, key) when is_map_key(@pages, key), do: "/#{site.slug}/#{@pages[key].path}"
  def page_path(_site, _key), do: nil

  @doc "The part of the admin a module is, as `active` in the shell."
  def area(key) when is_map_key(@pages, key), do: @pages[key].path
  def area("bookings"), do: :bookings

  def icon_name(key) when is_map_key(@pages, key), do: @pages[key].icon

  defp active?(active, key), do: @pages[key].path == active
  defp label(key), do: @pages[key].label

  @impl true
  def render(assigns) do
    ~H"""
    <div class="module-nav">
      <.link
        :for={module <- @modules}
        :if={page_path(@site, module.key)}
        navigate={page_path(@site, module.key)}
        class={["nav-item", active?(@active, module.key) && "active"]}
      >
        <.icon name={icon_name(module.key)} class="icon" />
        <span>{label(module.key)}</span>
        <span :if={Map.get(@badges, module.key, 0) > 0} class="nav-badge">{@badges[module.key]}</span>
      </.link>
    </div>
    """
  end
end
