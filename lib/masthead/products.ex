defmodule Masthead.Products do
  @moduledoc """
  The Products module: a catalogue without payments. How it looks is up to the site's
  theme; the module's settings (`settings/1`) have the currency.
  """
  import Ecto.Query

  alias Masthead.{Modules, Repo, Uploads}
  alias Masthead.Products.Product
  alias Masthead.Sites.Site
  alias Masthead.Uploads.Upload

  @currencies [{"EUR", "€"}, {"USD", "$"}, {"GBP", "£"}, {"CHF", "CHF "}, {"SEK", "SEK "}]
  @defaults %{"currency" => "EUR"}

  def currencies, do: Enum.map(@currencies, &elem(&1, 0))

  def list_products(site_id), do: Repo.all(ordered(site_id))

  @doc "What visitors see, optionally of one category (matched without regard for case)."
  def list_published(site_id, category \\ nil) do
    site_id |> ordered() |> where([p], p.published) |> in_category(category) |> Repo.all()
  end

  defp ordered(site_id),
    do: from(p in Product, where: p.site_id == ^site_id, order_by: [p.position, p.name, p.id])

  defp in_category(query, nil), do: query

  defp in_category(query, category),
    do: where(query, [p], fragment("lower(?)", p.category) == ^String.downcase(category))

  def get_product!(site_id, id), do: Repo.get_by!(Product, site_id: site_id, id: id)
  def get_product_by_slug(site_id, slug), do: Repo.get_by(Product, site_id: site_id, slug: slug)

  def get_published(site_id, slug),
    do: Repo.get_by(Product, site_id: site_id, slug: slug, published: true)

  def change_product(product, attrs \\ %{}), do: Product.changeset(product, attrs)

  def create_product(%Site{id: site_id}, attrs),
    do: %Product{site_id: site_id} |> Product.changeset(attrs) |> Repo.insert()

  def update_product(%Product{} = product, attrs),
    do: product |> Product.with_price_text() |> Product.changeset(attrs) |> Repo.update()

  def delete_product(%Product{} = product), do: Repo.delete(product)

  def categories(products) do
    products |> Enum.map(& &1.category) |> Enum.reject(&(&1 == "")) |> Enum.uniq()
  end

  @doc "Image URLs per product id. An image that was deleted is left out."
  def image_urls(site_id, products) do
    ids = Enum.flat_map(products, & &1.image_ids)

    urls =
      from(u in Upload, where: u.site_id == ^site_id and u.id in ^ids)
      |> Repo.all()
      |> Enum.filter(&Uploads.image?/1)
      |> Map.new(&{&1.id, Uploads.url(&1)})

    Map.new(products, &{&1.id, for(id <- &1.image_ids, url = urls[id], do: url)})
  end

  # ---- settings ----

  def settings(%Site{} = site),
    do: %{"currency" => Modules.setting(site, "products", "currency", @defaults["currency"])}

  @doc "Changes the currency; an unknown one becomes the default."
  def update_settings(%Site{} = site, %{"currency" => currency}) do
    known = if currency in currencies(), do: currency, else: @defaults["currency"]
    Modules.put_settings(site, "products", %{"currency" => known})
  end

  def update_settings(%Site{} = site, _nothing), do: Modules.put_settings(site, "products", %{})

  @doc ~S|`1250` in euros -> `"€12.50"`; no cents when there are none.|
  def format_price(nil, _currency), do: nil

  def format_price(cents, currency) do
    symbol = Map.get(Map.new(@currencies), currency, currency <> " ")

    if rem(cents, 100) == 0,
      do: "#{symbol}#{div(cents, 100)}",
      else: symbol <> Product.decimal(cents)
  end
end
