defmodule MastheadWeb.ModulePage do
  @moduledoc """
  Shows a module's own public page, such as the catalogue or the cart, in the template the
  site's theme has for it. Without the module, or a theme for it, these addresses are the
  owner's: a page there, or the theme's 404.
  """
  import Plug.Conn

  alias Masthead.Content
  alias Masthead.Themes.{Renderer, Support}
  alias MastheadWeb.{PublicController, ViewTracker}

  @doc "Whether the site has a page of module `key` to show at all."
  def shown?(conn, key), do: Support.shown?(conn.assigns.current_site, key)

  @doc "Whether the owner has a published page at that address, which keeps it."
  def own_page?(conn, slug),
    do: Content.get_published_page_by_slug(conn.assigns.current_site.id, slug) != nil

  @doc """
  `module` is what to show, as `Masthead.Themes.ModulePresenter.page/2` takes it.
  `track: false` leaves the visit out of the statistics.
  """
  def show(conn, module, opts \\ []) do
    site = conn.assigns.current_site
    published = Content.list_published_pages(site.id)

    html =
      Renderer.render_module(%{
        site: site,
        module: module,
        cart: get_session(conn, "cart"),
        pages: PublicController.nav_pages(site, published),
        posts: Content.list_published_posts(site.id)
      })

    conn
    |> track(Keyword.get(opts, :track, true))
    |> put_resp_content_type("text/html")
    |> send_resp(conn.status || 200, html)
  end

  defp track(conn, true), do: ViewTracker.call(conn, [])
  defp track(conn, false), do: conn

  @doc "The page the owner has at that address, or the theme's 404."
  def hand_over(conn, slug) do
    conn
    |> Map.update!(:params, &Map.put(&1, "slug", slug))
    |> PublicController.call(PublicController.init(:show_page))
  end
end
