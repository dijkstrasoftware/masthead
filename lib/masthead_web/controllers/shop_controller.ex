defmodule MastheadWeb.ShopController do
  @moduledoc """
  Buying on a site: the cart, going to pay, and the order's page afterwards.

  The cart is in the visitor's session, a cookie of that site alone. The worst a page
  elsewhere could do is fill it, and the customer sees that before paying. None of these pages count as visits.
  """
  use MastheadWeb, :controller

  alias Masthead.{Orders, Products}
  alias Masthead.Shop.{Cart, Order}
  alias Masthead.Themes.Support
  alias MastheadWeb.{ModulePage, ViewTracker}

  plug :keep_private
  plug :require_shop when action != :order

  defp keep_private(conn, _opts) do
    conn
    |> put_resp_header("cache-control", "private, no-store")
    |> put_resp_header("x-robots-tag", "noindex")
    |> put_resp_header("referrer-policy", "same-origin")
  end

  defp require_shop(conn, _opts) do
    if ModulePage.shown?(conn, "ecommerce"),
      do: conn,
      else: conn |> ModulePage.hand_over("cart") |> halt()
  end

  # ---- the cart ----

  defp cart(conn), do: get_session(conn, "cart") || %{}

  def cart(conn, _params) do
    if ModulePage.own_page?(conn, "cart"),
      do: ModulePage.hand_over(conn, "cart"),
      else: show_cart(conn, nil)
  end

  def add(conn, params) do
    product = Products.get_published(conn.assigns.current_site.id, text(params["product"]))
    quantity = number(params["quantity"])
    cart = if product && quantity, do: Cart.add(cart(conn), product.id, quantity)

    conn
    |> put_session("cart", cart || cart(conn))
    |> redirect(to: "/cart")
  end

  @doc """
  What a visitor sends with the cart: `quantity` by product id, a product id to `remove`,
  and `next=pay` with a `delivery` to order. A theme can do that with one form or several.
  """
  def change(conn, params) do
    cart = Enum.reduce(quantities(params), cart(conn), &change_quantity/2)
    conn = put_session(conn, "cart", cart)

    if params["next"] == "pay" and params["remove"] == nil,
      do: check_out(conn, cart, text(params["delivery"])),
      else: redirect(conn, to: "/cart")
  end

  # Only of what is in the cart already.
  defp change_quantity({id, quantity}, cart),
    do: if(is_map_key(cart, id), do: Cart.put(cart, id, quantity), else: cart)

  defp quantities(params), do: typed_quantities(params["quantity"]) ++ removed(params["remove"])

  defp typed_quantities(%{} = quantities),
    do: for({id, text} <- quantities, id =~ ~r/^\d{1,18}$/, n = number(text), do: {id, n})

  defp typed_quantities(_nothing), do: []

  defp removed(id) when is_binary(id), do: [{id, 0}]
  defp removed(_nothing), do: []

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
        redirect(conn, to: "/orders/" <> order.token)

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
    earlier = last_order(conn)
    reserved = if earlier, do: Orders.reserved(earlier), else: %{}
    lines = conn |> cart() |> Cart.lines(conn.assigns.current_site.id, reserved)
    ModulePage.show(conn, {:cart, lines, problem}, track: false)
  end

  # ---- afterwards ----

  # Also when the module is off by now: the customer did pay. The theme has to have a
  # template for it, though.
  def order(conn, %{"token" => token}) do
    site = conn.assigns.current_site

    order =
      if Support.supports_module?(site, "ecommerce"), do: Orders.get_by_token(site.id, token)

    if order,
      do: show_order(conn, order |> Orders.refresh() |> latest(order)),
      else: ModulePage.hand_over(conn, "orders")
  end

  defp latest({:ok, status, order}, _known), do: {order, status}
  defp latest({:error, _reason}, known), do: {known, :open}

  defp show_order(conn, {order, status}) do
    conn
    |> empty_cart(order, status)
    |> ModulePage.show({:order, order, status == :processing}, track: false)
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
