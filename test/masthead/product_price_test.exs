defmodule Masthead.ProductPriceTest do
  use ExUnit.Case, async: true
  alias Masthead.Products
  alias Masthead.Products.Product

  test "reads a price the way people type it" do
    assert Product.parse_price("12.50") == {:ok, 1250}
    assert Product.parse_price(" 12,5 ") == {:ok, 1250}
    assert Product.parse_price("12") == {:ok, 1200}
    assert Product.parse_price("") == {:ok, nil}

    for wrong <- ["-1", "1.234", "€5", "1.000,00", "x"],
        do: assert(Product.parse_price(wrong) == :error)
  end

  test "shows cents only when there are any" do
    assert Products.format_price(1205, "EUR") == "€12.05"
    assert Products.format_price(1200, "CHF") == "CHF 12"
    assert Products.format_price(nil, "EUR") == nil
  end
end
