defmodule Masthead.Products.Product do
  @moduledoc "Something a site shows in its catalogue."
  use Ecto.Schema
  import Ecto.Changeset
  import Masthead.Content.ChangesetHelpers, only: [ensure_slug: 2, normalize_options: 2]

  @max_cents 100_000_000

  schema "products" do
    belongs_to :site, Masthead.Sites.Site
    field :name, :string
    field :slug, :string
    field :summary, :string, default: ""
    field :description, :string, default: ""
    # The price as people type it, "12.50" or "12,50"; stored in cents.
    field :price, :string, virtual: true
    field :price_cents, :integer
    field :category, :string, default: ""
    field :image_ids, {:array, :integer}, default: []
    field :available, :boolean, default: true
    # How many are left; nil when that isn't counted.
    field :stock, :integer
    field :published, :boolean, default: false
    field :position, :integer, default: 0
    # Values for the `product_options` the site's theme declares.
    field :product_options, :map, default: %{}
    timestamps(type: :utc_datetime)
  end

  def changeset(product, attrs) do
    product
    |> cast(
      attrs,
      [
        :name,
        :slug,
        :summary,
        :description,
        :price,
        :category,
        :image_ids,
        :available,
        :published,
        :position,
        :product_options
      ],
      empty_values: []
    )
    |> normalize_options(:product_options)
    |> cast(attrs, [:stock])
    |> validate_number(:stock, greater_than_or_equal_to: 0, less_than: 1_000_000)
    |> trim([:name, :summary, :description, :category])
    |> validate_required([:name])
    |> validate_length(:name, max: 150)
    |> validate_length(:summary, max: 250)
    |> validate_length(:category, max: 60)
    |> validate_length(:image_ids, max: 12)
    |> validate_number(:position, greater_than: -1_000_000, less_than: 1_000_000)
    |> put_price()
    |> ensure_slug(:name)
    |> validate_required([:slug, :position, :available, :published])
    |> put_images()
    |> validate_format(:slug, ~r/^[a-z0-9]([a-z0-9-]{0,80}[a-z0-9])?$/,
      message: "lowercase letters, numbers, hyphens"
    )
    |> unique_constraint(:slug,
      name: :products_site_id_slug_index,
      message: "another product has this address"
    )
  end

  def sold_out?(%__MODULE__{} = product), do: not product.available or product.stock == 0

  defp trim(changeset, fields),
    do: Enum.reduce(fields, changeset, &update_change(&2, &1, fn text -> trimmed(text) end))

  defp trimmed(nil), do: ""
  defp trimmed(text), do: String.trim(text)

  defp put_images(changeset),
    do: update_change(changeset, :image_ids, fn ids -> ids || [] end)

  defp put_price(changeset) do
    case fetch_change(changeset, :price) do
      {:ok, text} -> put_cents(changeset, parse_price(text))
      :error -> changeset
    end
  end

  defp put_cents(changeset, {:ok, cents}) when cents == nil or cents <= @max_cents,
    do: put_change(changeset, :price_cents, cents)

  defp put_cents(changeset, _invalid),
    do: add_error(changeset, :price, "should look like 12.50")

  @doc ~S|"12,50" -> `{:ok, 1250}`; an empty price is `{:ok, nil}`.|
  def parse_price(text) do
    text = text |> to_string() |> String.trim() |> String.replace(",", ".")

    case Regex.run(~r/^(\d{1,9})(?:\.(\d{1,2}))?$/, text) do
      [_, whole] -> {:ok, String.to_integer(whole) * 100}
      [_, whole, part] -> {:ok, String.to_integer(whole) * 100 + cents(part)}
      nil when text == "" -> {:ok, nil}
      nil -> :error
    end
  end

  defp cents(part), do: part |> String.pad_trailing(2, "0") |> String.to_integer()

  @doc "Fills in `price`, so that a change to it, or clearing it, is seen as one."
  def with_price_text(product), do: %{product | price: price_text(product)}

  @doc "The price as typed, for the form."
  def price_text(%__MODULE__{price_cents: nil}), do: ""
  def price_text(%__MODULE__{price_cents: cents}), do: decimal(cents)

  def decimal(cents) do
    part = cents |> rem(100) |> Integer.to_string() |> String.pad_leading(2, "0")
    "#{div(cents, 100)}.#{part}"
  end
end
