defmodule MastheadWeb.PublicModuleController do
  @moduledoc """
  The public pages modules have of their own: the catalogue, a product, a form.

  They are shown in the theme's `page` template. A page the owner made at
  `/products` keeps that address, and without the module it's a plain 404.
  """
  use MastheadWeb, :controller

  import MastheadWeb.ModulePage, only: [show: 4, hand_over: 2]

  alias Masthead.{Content, Forms, Modules, Products, Shop}
  alias Masthead.Products.Product
  alias MastheadWeb.{ModuleContent, ModuleHTML, ShopController, ViewTracker}

  @no_room "This form can't take messages right now. Please try again next month, or get in touch another way."
  @too_many "You have sent several messages already. Please wait a few minutes."
  @again "Please check your message and send it again."

  # ---- products ----

  def products(conn, params) do
    site = conn.assigns.current_site

    if Modules.on?(site, "products") and not own_page?(site, "products"),
      do: show_catalogue(conn, site, text(params["category"])),
      else: hand_over(conn, "products")
  end

  defp own_page?(site, slug), do: Content.get_published_page_by_slug(site.id, slug) != nil

  defp show_catalogue(conn, site, category) do
    categories = site.id |> Products.list_published() |> Products.categories()
    current = Enum.find(categories, &(&1 == category))

    filters = ModuleHTML.filters(%{__changed__: nil, categories: categories, current: current})

    body =
      cart_link(conn) <>
        ModuleHTML.to_html(filters) <> ModuleContent.products_html(site, current)

    show(conn, Products.settings(site)["title"], "products", body)
  end

  defp cart_link(conn) do
    count = ShopController.cart_count(conn)
    if count > 0 and Shop.open?(conn.assigns.current_site), do: cart_link_html(count), else: ""
  end

  defp cart_link_html(count),
    do: ModuleHTML.to_html(ModuleHTML.cart_link(%{__changed__: nil, count: count}))

  def product(conn, %{"slug" => slug}) do
    site = conn.assigns.current_site
    product = if Modules.on?(site, "products"), do: Products.get_published(site.id, slug)

    if product,
      do: show(conn, product.name, "products/" <> slug, product_html(conn, site, product)),
      else: hand_over(conn, "products/" <> slug)
  end

  defp product_html(conn, site, product) do
    settings = Products.settings(site)
    buyable? = buyable?(site, product)

    %{
      __changed__: nil,
      product: product,
      images: Products.image_urls(site.id, [product])[product.id],
      price: Products.format_price(product.price_cents, settings["currency"]),
      description: Content.render_body(product.description, "markdown"),
      buyable?: buyable?,
      order_path: if(not buyable?, do: order_path(site, settings["order_form"], product))
    }
    |> ModuleHTML.product()
    |> ModuleHTML.to_html()
    |> then(&(cart_link(conn) <> &1))
  end

  defp buyable?(site, product) do
    not Product.sold_out?(product) and (product.price_cents || 0) > 0 and Shop.open?(site)
  end

  defp order_path(_site, slug, _product) when slug in [nil, ""], do: nil

  defp order_path(site, slug, product) do
    if Modules.on?(site, "forms") and Forms.get_form_by_slug(site.id, slug),
      do: "/forms/#{slug}?" <> URI.encode_query(about: product.name)
  end

  # ---- forms ----

  def form(conn, %{"slug" => slug} = params) do
    case find_form(conn, slug) do
      nil -> hand_over(conn, "forms/" <> slug)
      form -> show_form(conn, form, form_body(form, params))
    end
  end

  defp form_body(form, %{"sent" => _}),
    do: ModuleHTML.to_html(ModuleHTML.sent(%{__changed__: nil, message: form.success_message}))

  defp form_body(form, params), do: ModuleContent.form_html(form, %{about: text(params["about"])})

  def submit(conn, %{"slug" => slug} = params) do
    case find_form(conn, slug) do
      nil -> hand_over(conn, "forms/" <> slug)
      form -> take_in(conn, form, params)
    end
  end

  defp take_in(conn, form, params) do
    cond do
      # Only a bot fills in what nobody can see. It may think that it worked.
      params["website"] not in [nil, ""] ->
        thank(conn, form)

      not ModuleContent.valid_token?(form, text(params["token"]) || "") ->
        retry(conn, form, params, @again)

      true ->
        store(conn, form, params)
    end
  end

  defp store(conn, form, params) do
    site = conn.assigns.current_site
    opts = [about: text(params["about"]), sender_hash: ViewTracker.visitor_hash(conn, site.id)]

    case Forms.submit(site, form, params, opts) do
      {:ok, _message} -> thank(conn, form)
      {:error, :full} -> retry(conn, form, params, @no_room)
      {:error, :too_many} -> retry(conn, form, params, @too_many)
      {:error, errors} -> retry(conn, form, params, "Please check the marked fields.", errors)
    end
  end

  # A redirect, so that reloading the page doesn't send the message twice.
  defp thank(conn, form), do: redirect(conn, to: "/forms/#{form.slug}?sent=1")

  defp retry(conn, form, params, problem, errors \\ %{}) do
    values = Map.filter(params, fn {_key, value} -> is_binary(value) end)
    assigns = %{values: values, errors: errors, problem: problem, about: text(params["about"])}

    conn
    |> put_status(:unprocessable_entity)
    |> show_form(form, ModuleContent.form_html(form, assigns))
  end

  defp find_form(conn, slug) do
    site = conn.assigns.current_site
    if Modules.on?(site, "forms"), do: Forms.get_form_by_slug(site.id, slug)
  end

  defp show_form(conn, form, body), do: show(conn, form.name, "forms/" <> form.slug, body)

  defp text(value) when is_binary(value) and value != "", do: String.slice(value, 0, 2000)
  defp text(_value), do: nil
end
