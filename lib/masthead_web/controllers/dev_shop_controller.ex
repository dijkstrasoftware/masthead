defmodule MastheadWeb.DevShopController do
  @moduledoc """
  The payment page of `Masthead.Shop.Local`, which only pretends. Routed with
  `dev_routes` alone, so production doesn't have it.
  """
  use MastheadWeb, :controller

  alias Masthead.{Orders, Products, Repo, Sites}
  alias Masthead.Shop.Order

  def checkout(conn, %{"token" => token}) do
    order = Repo.get_by!(Order, token: token)
    total = Products.format_price(order.total_cents, order.currency)

    address =
      if order.delivery == "shipping",
        do: field("line1", "Address", "Main Street 1") <> field("city", "City", "Utrecht")

    html(conn, """
    <!doctype html><meta charset="utf-8"><title>Test payment</title>
    <body style="font:16px/1.6 system-ui;max-width:34rem;margin:4rem auto;padding:0 1rem">
    <h1>Test payment</h1><p>This only exists on your own machine. No money moves.</p>
    <p>Order #{order.number}, <strong>#{total}</strong></p>
    <form method="post">
      <input type="hidden" name="_csrf_token" value="#{get_csrf_token()}">
      #{field("name", "Name", "Sam Example")}#{field("email", "Email", "sam@example.com")}#{address}
      <button name="what" value="pay">Pretend to pay</button>
      <button name="what" value="fail">Let it expire</button>
    </form>
    <p><a href="#{shop(order)}/cart">Go back</a></p>
    """)
  end

  def pay(conn, %{"token" => token} = params) do
    order = Repo.get_by!(Order, token: token)
    Orders.settle(order, outcome(params))
    redirect(conn, external: "#{shop(order)}/orders/#{token}")
  end

  defp outcome(%{"what" => "pay"} = params) do
    address =
      if params["line1"],
        do: %{"line1" => params["line1"], "city" => params["city"], "country" => "NL"}

    customer = params |> Map.take(~w(name email)) |> Map.put("address", address)
    %{status: :paid, payment_id: "local_payment_" <> params["token"], customer: customer}
  end

  defp outcome(_params), do: %{status: :failed}

  defp shop(order), do: Sites.public_url(Repo.get!(Sites.Site, order.site_id)) <> "/shop"

  defp field(name, label, value),
    do: ~s(<p><label>#{label} <input name="#{name}" value="#{value}"></label></p>)
end
