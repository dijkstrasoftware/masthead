defmodule MastheadWeb.ModulePage do
  @moduledoc """
  Shows a module's own public page, such as the catalogue or the cart, in the theme's
  `page` template.
  """
  import Plug.Conn

  alias Masthead.Content
  alias Masthead.Themes.Renderer
  alias MastheadWeb.{ModuleContent, PublicController, ViewTracker}

  @doc "`track: false` leaves the visit out of the statistics."
  def show(conn, title, path, body, opts \\ []) do
    site = conn.assigns.current_site
    published = Content.list_published_pages(site.id)

    html =
      Renderer.render_page(%{
        site: site,
        page: ModuleContent.virtual_page(title, path),
        pages: PublicController.nav_pages(site, published),
        posts: Content.list_published_posts(site.id),
        body_html: ~s(<h1 class="mh-title">#{Plug.HTML.html_escape(title)}</h1>) <> body
      })

    conn
    |> track(Keyword.get(opts, :track, true))
    |> put_resp_content_type("text/html")
    |> send_resp(conn.status || 200, single_title(html, title))
  end

  defp track(conn, true), do: ViewTracker.call(conn, [])
  defp track(conn, false), do: conn

  # Some themes put a page's title above it and others leave that to the page. The
  # heading here is only for the second kind.
  defp single_title(html, title) do
    ours = ~s(<h1 class="mh-title">#{Plug.HTML.html_escape(title)}</h1>)

    if theme_title?(String.replace(html, ours, ""), title),
      do: String.replace(html, ours, ""),
      else: html
  end

  defp theme_title?(html, title) do
    ~r/<h1[^>]*>(.*?)<\/h1>/s
    |> Regex.scan(html, capture: :all_but_first)
    |> Enum.any?(fn [heading] -> plain(heading) == title end)
  end

  defp plain(html) do
    html
    |> String.replace(~r/<[^>]*>/, "")
    |> Masthead.Themes.Sandbox.html_unescape()
    |> String.trim()
  end

  @doc "The page the owner has at that address, or the theme's 404."
  def hand_over(conn, slug) do
    conn
    |> Map.update!(:params, &Map.put(&1, "slug", slug))
    |> PublicController.call(PublicController.init(:show_page))
  end
end
