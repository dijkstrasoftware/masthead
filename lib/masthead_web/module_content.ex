defmodule MastheadWeb.ModuleContent do
  @moduledoc """
  Puts modules on a site's public pages: embeds such as `[form:contact]` in a
  page or post, and the catalogue in the menu.

  The text of a page without embeds costs nothing here, and with the `modules`
  feature off nothing is touched at all.
  """
  alias Masthead.Content.Page
  alias Masthead.{Bookings, Forms, Modules, Products}
  alias MastheadWeb.{BookingHTML, ModuleHTML}

  # With the paragraph Markdown puts around an embed on a line of its own.
  @embed ~r/<p>\s*\[(form|products|booking)(?::([^\]\n]{1,80}))?\]\s*<\/p>|\[(form|products|booking)(?::([^\]\n]{1,80}))?\]/

  @token_salt "module-form"
  @min_seconds 2
  @max_seconds 60 * 60 * 24

  @doc """
  Replaces the embeds in a body. An `:html` body is final; a `:liquid` one is
  still to be rendered, so what a form says can't be taken for Liquid.
  """
  def embed(body, site, kind) when is_binary(body) do
    if Modules.enabled?() and body =~ @embed,
      do: replace(body, site, kind, Modules.list_on(site)),
      else: body
  end

  defp replace(body, site, kind, modules) do
    on = Enum.map(modules, & &1.key)

    Regex.replace(@embed, body, fn whole, name, arg, bare_name, bare_arg ->
      name = name <> bare_name
      arg = unescape(arg <> bare_arg)
      name |> render(arg, site, on) |> or_unchanged(whole, name, arg) |> escape(kind)
    end)
  end

  # `[form]` alone is just text someone wrote.
  defp or_unchanged(_html, whole, "form", ""), do: whole
  defp or_unchanged(html, _whole, _name, _arg), do: html

  defp unescape(text), do: text |> Masthead.Themes.Sandbox.html_unescape() |> String.trim()

  defp escape(html, :html), do: html

  defp escape(html, :liquid),
    do: html |> String.replace("{{", "&#123;{") |> String.replace("{%", "&#123;%")

  defp render("form", slug, site, on) do
    form = if "forms" in on, do: Forms.get_form_by_slug(site.id, slug)
    if form, do: form_html(form), else: ""
  end

  defp render("products", category, site, on) do
    if "products" in on, do: products_html(site, blank_to_nil(category)), else: ""
  end

  # Until there is something to book it stays away.
  defp render("booking", _arg, site, on) do
    if "bookings" in on and Bookings.open?(site), do: services_html(site), else: ""
  end

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(text), do: text

  @doc "A form, with what went wrong when it was sent before."
  def form_html(form, assigns \\ %{}) do
    %{form: form, token: token(form), values: %{}, errors: %{}, problem: nil, about: nil}
    |> Map.merge(assigns)
    |> Map.put(:__changed__, nil)
    |> ModuleHTML.form()
    |> ModuleHTML.to_html()
  end

  def products_html(site, category) do
    products = Products.list_published(site.id, category)

    %{
      __changed__: nil,
      products: products,
      images: Products.image_urls(site.id, products),
      currency: Products.settings(site)["currency"]
    }
    |> ModuleHTML.products()
    |> ModuleHTML.to_html()
  end

  def services_html(site) do
    ModuleHTML.to_html(
      BookingHTML.services(%{__changed__: nil, services: Bookings.list_services(site.id)})
    )
  end

  # ---- the form token ----

  # Says when the form was shown: a form sent within a moment wasn't filled in by
  # a person, and one without a token didn't come from the site at all.
  def token(form),
    do: Phoenix.Token.sign(MastheadWeb.Endpoint, @token_salt, {form.id, now()})

  def valid_token?(form, token) do
    case Phoenix.Token.verify(MastheadWeb.Endpoint, @token_salt, token, max_age: @max_seconds) do
      {:ok, {id, shown_at}} -> id == form.id and now() - shown_at >= @min_seconds
      _ -> false
    end
  end

  defp now, do: System.system_time(:second)

  # ---- the menu ----

  @doc "`pages` with the catalogue and the bookings after them, when the site has them to show."
  def with_nav(pages, site, all_pages) do
    catalogue =
      if catalogue_in_menu?(site, all_pages),
        do: [virtual_page(Products.settings(site)["title"], "products")],
        else: []

    pages ++ catalogue ++ bookings_in_menu(site, all_pages)
  end

  defp bookings_in_menu(site, all_pages) do
    shown? =
      Modules.on?(site, "bookings") and not Enum.any?(all_pages, &(&1.slug == "book")) and
        Bookings.settings(site)["show_in_nav"] and Bookings.open?(site)

    if shown?, do: [virtual_page(Bookings.settings(site)["title"], "book")], else: []
  end

  defp catalogue_in_menu?(site, all_pages) do
    Modules.on?(site, "products") and not Enum.any?(all_pages, &(&1.slug == "products")) and
      Products.settings(site)["show_in_nav"] and Products.any_published?(site.id)
  end

  @doc "A page that isn't in the database, for the theme's `page` template."
  def virtual_page(title, slug), do: %Page{title: title, slug: slug, published: true}
end
