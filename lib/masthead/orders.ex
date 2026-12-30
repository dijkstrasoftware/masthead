defmodule Masthead.Orders do
  @moduledoc """
  Orders of a shop (`Masthead.Shop`), from checkout to refund.

  Placing an order reserves its stock and sends the customer to pay. What came of the
  payment reaches `settle/2` in three ways: the provider's webhook, the customer coming
  back to the order's page, and `Masthead.Workers.SettleOrder` for when neither did. It
  may arrive more than once, so settling an order twice changes nothing.

  Every change of status happens with the order's row locked.
  """
  import Ecto.Query

  alias Masthead.Accounts.{User, UserNotifier}
  alias Masthead.Products.Product
  alias Masthead.{Products, Repo, Shop, Sites}
  alias Masthead.Shop.{Cart, Order}
  alias Masthead.Sites.Site
  alias Masthead.Workers.SettleOrder

  @first_number 1001
  # Unpaid orders one visitor can have, as each of them reserves stock.
  @max_pending 5

  # ---- reading ----

  @doc "Orders that were paid, newest first; `:open` ones are still to be sent or picked up."
  def list(site_id, which \\ :all, limit \\ 200) do
    Repo.all(
      from o in Order,
        where: o.site_id == ^site_id and o.status in ^statuses(which),
        order_by: [desc: o.id],
        limit: ^limit
    )
  end

  def count(site_id, which) do
    query = from o in Order, where: o.site_id == ^site_id and o.status in ^statuses(which)
    Repo.aggregate(query, :count)
  end

  defp statuses(:open), do: ["paid"]
  defp statuses(:all), do: ~w(paid fulfilled refunded)

  @doc "An order that was paid. The others hold nothing an owner has to see."
  def get!(site_id, id) do
    Repo.one!(
      from o in Order,
        where: o.site_id == ^site_id and o.id == ^id and o.status in ^statuses(:all)
    )
  end

  def get_by_token(site_id, token), do: Repo.get_by(Order, site_id: site_id, token: token)

  def items_cents(%Order{} = order), do: order.total_cents - order.shipping_cents

  @doc "The stock an unpaid order holds, by product id."
  def reserved(%Order{status: "pending", items: items}),
    do: Map.new(items, &{&1["product_id"], &1["quantity"]})

  def reserved(_order), do: %{}

  # ---- placing ----

  @doc """
  Orders what is in `cart` and answers `{:ok, order, url}`, with where to pay.
  `{:error, reason}` is a sentence for the customer, and leaves nothing behind.
  """
  def place(%Site{} = site, cart, delivery, visitor_hash) do
    settings = Shop.settings(site)

    cond do
      not Shop.open?(site) ->
        {:error, "This shop is closed at the moment."}

      delivery not in Shop.deliveries(settings) ->
        {:error, "Choose how you want to receive your order."}

      pending(site.id, visitor_hash) >= @max_pending ->
        {:error, "You have several unpaid orders. Please try again in half an hour."}

      true ->
        reserve(site, cart, delivery, settings, visitor_hash)
    end
  end

  defp pending(site_id, visitor_hash) do
    Repo.aggregate(
      from(o in Order,
        where: o.site_id == ^site_id and o.visitor_hash == ^visitor_hash and o.status == "pending"
      ),
      :count
    )
  end

  defp reserve(site, cart, delivery, settings, visitor_hash) do
    shipping = Shop.shipping_cents(settings, delivery)

    order = %Order{
      site_id: site.id,
      token: Base.url_encode64(:crypto.strong_rand_bytes(24), padding: false),
      delivery: delivery,
      currency: Products.settings(site)["currency"],
      shipping_cents: shipping,
      account_id: settings["account_id"],
      visitor_hash: visitor_hash
    }

    case Repo.transact(fn -> insert(order, cart) end) do
      {:ok, order} -> start_payment(site, order, settings)
      {:error, reason} -> {:error, reason}
    end
  end

  defp insert(order, cart) do
    # One at a time per site: for the number, and so that no two take the last one.
    Repo.one!(from s in Site, where: s.id == ^order.site_id, select: s.id, lock: "FOR UPDATE")
    lines = Cart.lines(cart, order.site_id)

    with :ok <- check(lines) do
      Enum.each(lines, &take_stock(&1.product.id, &1.quantity))

      order =
        Repo.insert!(%{
          order
          | number: next_number(order.site_id),
            items: Enum.map(lines, &item/1),
            total_cents: Cart.total(lines) + order.shipping_cents
        })

      # Together with the order, so that no reservation can outlive a crash.
      %{order_id: order.id} |> SettleOrder.new(schedule_in: {35, :minutes}) |> Oban.insert!()
      {:ok, order}
    end
  end

  defp check([]), do: {:error, "Your cart is empty."}

  defp check(lines) do
    case Enum.find(lines, & &1.problem) do
      nil -> :ok
      line -> {:error, "#{line.product.name}: #{String.downcase(line.problem)}."}
    end
  end

  defp item(%{product: product, quantity: quantity}) do
    %{
      "product_id" => product.id,
      "name" => product.name,
      "price_cents" => product.price_cents,
      "quantity" => quantity
    }
  end

  defp next_number(site_id) do
    last = Repo.one(from o in Order, where: o.site_id == ^site_id, select: max(o.number))
    (last || @first_number - 1) + 1
  end

  defp start_payment(site, order, settings) do
    page = "#{Sites.public_url(site)}/shop"

    checkout =
      order
      |> Map.take([:token, :account_id, :items, :currency, :delivery, :shipping_cents])
      |> Map.merge(%{
        description: "Order #{order.number} at #{site.name}",
        countries: settings["countries"],
        success_url: "#{page}/orders/#{order.token}",
        cancel_url: "#{page}/cart"
      })
      |> Shop.provider().create_checkout()

    case checkout do
      {:ok, %{id: id, url: url}} -> {:ok, change!(order, checkout_id: id), url}
      {:error, reason} -> payment_refused(order, reason)
    end
  end

  # The reason is the provider's, for the shop's owner. A customer can't act on it.
  defp payment_refused(order, reason) do
    require Logger
    Logger.warning("order #{order.id} can't be paid: #{inspect(reason)}")
    settle(order, %{status: :failed})
    {:error, "Paying doesn't work at the moment. Please try again later."}
  end

  # ---- what came of the payment ----

  @doc "Handles the provider's webhook."
  def handle_webhook(raw_body, headers) do
    case Shop.provider().parse_event(raw_body, headers) do
      {:ok, event} -> handle_event(event)
      :ignore -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  # The account is checked as well: an owner can start payments on their own account
  # with any reference they like, also that of another shop's order.
  defp handle_event({:checkout, account_id, token, checkout}) do
    order = Repo.get_by(Order, token: token, account_id: account_id)
    if order, do: settle(order, checkout)
    :ok
  end

  defp handle_event({:refunded, account_id, payment_id, cents}) do
    order = Repo.get_by(Order, payment_id: payment_id, account_id: account_id)
    if order, do: refunded(order, cents)
    :ok
  end

  @doc "Asks the provider how an unpaid order stands, and settles it."
  def refresh(%Order{status: "pending", checkout_id: id} = order) when is_binary(id) do
    with {:ok, checkout} <- Shop.provider().fetch_checkout(order),
         do: {:ok, checkout.status, settle(order, checkout)}
  end

  # The payment never started: a crash came between.
  def refresh(%Order{status: "pending"} = order),
    do: {:ok, :failed, settle(order, %{status: :failed})}

  def refresh(%Order{} = order), do: {:ok, :settled, order}

  @doc """
  Gives up an unpaid order, so that its customer can order anew. Answers the order,
  which turns out to be paid if they did both at once.
  """
  def abandon(%Order{status: "pending", checkout_id: id} = order) when is_binary(id) do
    case Shop.provider().expire_checkout(order) do
      :ok -> settle(order, %{status: :failed})
      {:error, _reason} -> latest(order, refresh(order))
    end
  end

  def abandon(%Order{} = order), do: order

  defp latest(_order, {:ok, _status, order}), do: order
  defp latest(order, {:error, _reason}), do: order

  @doc "Writes how a payment ended. Answers the order as it is now."
  def settle(%Order{} = order, %{status: :paid} = checkout),
    do: with_lock(order, &paid(&1, checkout))

  def settle(%Order{} = order, %{status: :failed}), do: with_lock(order, &failed/1)
  def settle(%Order{} = order, _still_open), do: order

  defp paid(%Order{status: status} = order, checkout) when status in ~w(pending canceled) do
    # Paid after all, when its stock had already been given back.
    if status == "canceled", do: Enum.each(order.items, &take_again/1)
    customer = checkout.customer

    order =
      change!(order,
        status: "paid",
        payment_id: checkout.payment_id,
        paid_at: DateTime.utc_now(:second),
        name: short(customer["name"]),
        email: short(customer["email"]),
        phone: short(customer["phone"]),
        address: customer["address"]
      )

    tell_paid(order)
    order
  end

  defp paid(order, _checkout), do: order

  defp short(nil), do: nil
  defp short(text), do: String.slice(text, 0, 250)

  defp failed(%Order{status: "pending"} = order) do
    return_stock(order)
    change!(order, status: "canceled")
  end

  defp failed(order), do: order

  defp tell_paid(order) do
    site = Repo.get!(Site, order.site_id)
    if order.email, do: UserNotifier.deliver_order_confirmation(order, site, Shop.settings(site))

    for member <- Sites.list_members(site),
        User.confirmed?(member),
        do: UserNotifier.deliver_order_received(member, site, order)
  end

  # ---- stock ----

  # Products that aren't counted have no stock, and stay that way.
  defp take_stock(product_id, quantity) do
    Repo.update_all(from(p in Product, where: p.id == ^product_id and not is_nil(p.stock)),
      inc: [stock: -quantity]
    )
  end

  defp take_again(item) do
    left = dynamic([p], fragment("greatest(? - ?, 0)", p.stock, ^item["quantity"]))
    query = from p in Product, where: p.id == ^item["product_id"] and not is_nil(p.stock)
    Repo.update_all(update(query, ^[set: [stock: left]]), [])
  end

  defp return_stock(order) do
    for item <- order.items, do: take_stock(item["product_id"], -item["quantity"])
  end

  # ---- after the payment ----

  @doc "Marks an order as sent, or ready to be picked up, and tells the customer."
  def fulfill(%Order{} = order) do
    before = order.status
    order = with_lock(order, &fulfilled/1)

    if before == "paid" and order.status == "fulfilled",
      do: tell(order, &UserNotifier.deliver_order_fulfilled/3)

    order
  end

  defp fulfilled(%Order{status: "paid"} = order),
    do: change!(order, status: "fulfilled", fulfilled_at: DateTime.utc_now(:second))

  defp fulfilled(order), do: order

  @doc "Pays all of it back. Stock returns if the order hadn't left yet."
  def refund(%Order{status: status} = order) when status in ~w(paid fulfilled) do
    with :ok <- Shop.provider().refund(order), do: {:ok, refunded(order, order.total_cents)}
  end

  def refund(_order), do: {:error, "This order can't be refunded."}

  # Also for what the owner refunds, in part or whole, in the provider's own dashboard.
  defp refunded(order, cents), do: with_lock(order, &write_refund(&1, cents))

  defp write_refund(%Order{status: status} = order, cents)
       when status in ~w(paid fulfilled) and cents >= order.total_cents do
    if status == "paid", do: return_stock(order)
    order = change!(order, status: "refunded", refunded_cents: order.total_cents)
    tell(order, &UserNotifier.deliver_order_refunded/3)
    order
  end

  defp write_refund(%Order{status: status} = order, cents) when status in ~w(paid fulfilled),
    do: change!(order, refunded_cents: max(cents, order.refunded_cents))

  defp write_refund(order, _cents), do: order

  defp tell(%Order{email: nil}, _deliver), do: :ok

  defp tell(order, deliver) do
    site = Repo.get!(Site, order.site_id)
    deliver.(order, site, Shop.settings(site))
  end

  @doc "Deletes an order that is finished, with the customer's details."
  def delete(%Order{status: status} = order) when status in ~w(fulfilled refunded),
    do: Repo.delete(order)

  def delete(_order), do: {:error, "Send or refund this order first."}

  # ---- writing ----

  defp with_lock(order, fun) do
    {:ok, order} =
      Repo.transact(fn ->
        {:ok, fun.(Repo.one!(from o in Order, where: o.id == ^order.id, lock: "FOR UPDATE"))}
      end)

    order
  end

  defp change!(order, changes), do: order |> Ecto.Changeset.change(changes) |> Repo.update!()
end
