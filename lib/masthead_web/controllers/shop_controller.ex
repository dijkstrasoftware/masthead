defmodule MastheadWeb.ShopController do
  @moduledoc """
  Buying on a site: the cart, going to pay, and the order's page afterwards.

  The cart is in the visitor's session, a cookie of that site alone. The worst a page
  elsewhere could do is fill it, and the customer sees that before paying. None of these pages count as visits.
  """
  use MastheadWeb, :controller

  alias Masthead.{Content, Modules, Orders, Products, Shop}
  alias Masthead.Shop.{Cart, Order}
  alias MastheadWeb.{ModuleHTML, ModulePage, ViewTracker}

  plug :keep_private
  plug :require_shop when action != :order

  defp keep_private(conn, _opts) do
    conn
    |> put_resp_header("cache-control", "private, no-store")
    |> put_resp_header("x-robots-tag", "noindex")
    |> put_resp_header("referrer-policy", "same-origin")
  end

  defp require_shop(conn, _opts) do
    if Modules.on?(conn.assigns.current_site, "ecommerce"),
      do: conn,
      else: conn |> ModulePage.hand_over("shop/cart") |> halt()
  end

  # ---- the cart ----

  @doc "How many things are in this visitor's cart."
  def cart_count(conn), do: conn |> cart() |> Cart.count()

  defp cart(conn), do: get_session(conn, "cart") || %{}

  def cart(conn, _params), do: show_cart(conn, nil)

  def add(conn, params) do
    product = Products.get_published(conn.assigns.current_site.id, text(params["product"]))
    quantity = number(params["quantity"])
    cart = if product && quantity, do: Cart.add(cart(conn), product.id, quantity)

    conn
    |> put_session("cart", cart || cart(conn))
    |> redirect(to: "/shop/cart")
  end

  @doc "The cart's one form: new quantities, and then perhaps on to paying."
  def change(conn, params) do
    cart = Enum.reduce(quantities(params), cart(conn), &change_quantity/2)
    conn = put_session(conn, "cart", cart)

    if params["next"] == "pay",
      do: check_out(conn, cart, text(params["delivery"])),
      else: redirect(conn, to: "/shop/cart")
  end

  # Only of what is in the cart already.
  defp change_quantity({id, quantity}, cart),
    do: if(is_map_key(cart, id), do: Cart.put(cart, id, quantity), else: cart)

  defp quantities(%{"quantity" => %{} = quantities, "remove" => id}) when is_binary(id),
    do: quantities(%{"quantity" => Map.put(quantities, id, "0")})

  defp quantities(%{"quantity" => %{} = quantities}),
    do: for({id, text} <- quantities, id =~ ~r/^\d{1,18}$/, n = number(text), do: {id, n})

  defp quantities(_params), do: []

  defp number(text) when is_binary(text) do
    case Integer.parse(text) do
      {number, ""} when number in 0..9999 -> number
      _ -> nil
    end
  end

  defp number(_other), do: nil

  # ---- paying ----

  # Someone who comes back from the payment page without paying orders anew. Unless
  # they did pay, in another tab.
  defp check_out(conn, cart, delivery) do
    earlier = last_order(conn)

    case earlier && Orders.abandon(earlier) do
      %Order{status: status} = order
      when status in ~w(paid fulfilled) and earlier.status == "pending" ->
        redirect(conn, to: "/shop/orders/" <> order.token)

      _unpaid ->
        place(conn, cart, delivery)
    end
  end

  defp place(conn, cart, delivery) do
    site = conn.assigns.current_site

    case Orders.place(site, cart, delivery, ViewTracker.visitor_hash(conn, site.id)) do
      {:ok, order, url} -> conn |> put_session("order", order.token) |> redirect(external: url)
      {:error, reason} -> conn |> put_status(:unprocessable_entity) |> show_cart(reason)
    end
  end

  defp last_order(conn) do
    token = get_session(conn, "order")
    if token, do: Orders.get_by_token(conn.assigns.current_site.id, token)
  end

  defp show_cart(conn, problem) do
    site = conn.assigns.current_site
    settings = Shop.settings(site)
    earlier = last_order(conn)
    lines = Cart.lines(cart(conn), site.id, if(earlier, do: Orders.reserved(earlier), else: %{}))

    body =
      ModuleHTML.cart(%{
        __changed__: nil,
        lines: lines,
        images: Products.image_urls(site.id, Enum.map(lines, & &1.product)),
        currency: Products.settings(site)["currency"],
        deliveries: Shop.deliveries(settings),
        settings: settings,
        terms: terms(site, settings["terms_page"]),
        open?: Shop.open?(site),
        problem: problem
      })

    ModulePage.show(conn, "Your cart", "shop/cart", ModuleHTML.to_html(body), track: false)
  end

  defp terms(_site, nil), do: nil
  defp terms(site, slug), do: Content.get_published_page_by_slug(site.id, slug)

  # ---- afterwards ----

  # Also when the module is off by now: the customer did pay.
  def order(conn, %{"token" => token}) do
    case Orders.get_by_token(conn.assigns.current_site.id, token) do
      nil -> ModulePage.hand_over(conn, "shop/orders")
      order -> show_order(conn, order |> Orders.refresh() |> latest(order))
    end
  end

  defp latest({:ok, status, order}, _known), do: {order, status}
  defp latest({:error, _reason}, known), do: {known, :open}

  defp show_order(conn, {order, status}) do
    site = conn.assigns.current_site

    body =
      ModuleHTML.order(%{
        __changed__: nil,
        order: order,
        processing?: status == :processing,
        settings: Shop.settings(site)
      })

    title = "Order #{order.number}"

    conn
    |> empty_cart(order, status)
    |> ModulePage.show(title, "shop/orders", ModuleHTML.to_html(body), track: false)
  end

  # Only the first time, by the one who ordered: they may be shopping again.
  defp empty_cart(conn, order, status) do
    bought? = order.status not in ~w(pending canceled) or status == :processing

    if bought? and get_session(conn, "order") == order.token,
      do: conn |> delete_session("cart") |> delete_session("order"),
      else: conn
  end

  defp text(value) when is_binary(value), do: String.slice(value, 0, 200)
  defp text(_value), do: ""
end
