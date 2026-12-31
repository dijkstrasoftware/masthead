defmodule MastheadWeb.AdminLive.ModuleNav do
  @moduledoc """
  The sidebar's items for the modules a site has. A component of its own, so that the site's modules are read when a
  page opens and not again on every change to it.
  """
  use MastheadWeb, :live_component

  alias Masthead.Modules

  # Where a module lives in the admin, by key.
  @pages %{"forms" => {:forms, "hero-inbox"}, "products" => {:products, "hero-shopping-bag"}}

  @impl true
  def update(%{reload: true}, socket),
    do: {:ok, assign(socket, modules: Modules.list_on(socket.assigns.site))}

  def update(%{site: site, active: active}, socket) do
    socket = assign(socket, active: active)

    {:ok,
     if(socket.assigns[:site] == site,
       do: socket,
       else: assign(socket, site: site, modules: Modules.list_on(site))
     )}
  end

  @doc "Reads the modules again, for a page that hears they changed."
  def reload, do: send_update(__MODULE__, id: "module-nav", reload: true)

  @doc "The admin page of a module that has one."
  def page_path(site, key) when is_map_key(@pages, key), do: "/#{site.slug}/#{key}"
  def page_path(_site, _key), do: nil

  @doc "The part of the admin a module is, as `active` in the shell."
  def area(key) when is_map_key(@pages, key), do: elem(@pages[key], 0)
  def area("ecommerce"), do: :orders
  def area("bookings"), do: :bookings

  def icon_name(key) when is_map_key(@pages, key), do: elem(@pages[key], 1)
  def icon_name("ecommerce"), do: "hero-credit-card"
  def icon_name("bookings"), do: "hero-calendar-days"

  defp active?(active, key), do: match?({^active, _icon}, @pages[key])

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
        <span>{module.name}</span>
      </.link>
    </div>
    """
  end
end
