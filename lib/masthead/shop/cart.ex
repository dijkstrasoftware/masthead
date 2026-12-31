defmodule Masthead.Shop.Cart do
  @moduledoc """
  A visitor's cart: quantities by product id, both as they come out of the session.
  Prices and stock are looked up each time, so an old cart can't buy at old prices.
  """
  import Ecto.Query

  alias Masthead.Products.Product
  alias Masthead.Repo

  @max_lines 50
  @max_quantity 99

  def max_quantity, do: @max_quantity

  def add(cart, id, quantity) when is_integer(quantity) and quantity > 0,
    do: put(cart, id, Map.get(cart, to_string(id), 0) + quantity)

  def add(cart, _id, _quantity), do: cart

  @doc "Sets a quantity; zero takes the product out."
  def put(cart, id, quantity) when is_integer(quantity) and quantity > 0 do
    id = to_string(id)

    if is_map_key(cart, id) or map_size(cart) < @max_lines,
      do: Map.put(cart, id, min(quantity, @max_quantity)),
      else: cart
  end

  def put(cart, id, 0), do: Map.delete(cart, to_string(id))
  def put(cart, _id, _quantity), do: cart

  def count(cart), do: cart |> Map.values() |> Enum.sum()

  @doc """
  The cart's lines, by name, with a `problem` where one can't be bought like this
  (a message of `Masthead.Themes.Messages`).
  Products that are gone are left out. `reserved` has the stock, by product id, that
  this visitor's own unfinished order is holding.
  """
  def lines(cart, site_id, reserved \\ %{}) do
    ids = Enum.map(Map.keys(cart), &String.to_integer/1)

    products =
      Repo.all(
        from p in Product,
          where: p.site_id == ^site_id and p.id in ^ids and p.published and p.price_cents > 0,
          order_by: [p.name, p.id]
      )

    for product <- products do
      quantity = cart[to_string(product.id)]
      left = product.stock && product.stock + Map.get(reserved, product.id, 0)

      %{
        product: product,
        quantity: quantity,
        cents: quantity * product.price_cents,
        problem: problem(product, left, quantity)
      }
    end
  end

  defp problem(%Product{available: false}, _left, _quantity), do: {"sold_out", %{}}
  defp problem(_product, 0, _quantity), do: {"sold_out", %{}}
  defp problem(_product, left, quantity) when quantity > left, do: {"only_left", %{count: left}}
  defp problem(_product, _left, _quantity), do: nil

  def total(lines), do: lines |> Enum.map(& &1.cents) |> Enum.sum()
end
