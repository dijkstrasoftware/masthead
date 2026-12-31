defmodule Masthead.Shop.Order do
  @moduledoc """
  What a customer bought. `items` is a copy, so that it keeps saying what was bought
  when the products change: `product_id`, `name`, `price_cents` and `quantity`.

  Statuses: `pending` (being paid; its stock is reserved), `canceled` (never paid),
  `paid`, `fulfilled` (sent or picked up) and `refunded`.
  """
  use Ecto.Schema

  schema "orders" do
    belongs_to :site, Masthead.Sites.Site
    field :number, :integer
    field :token, :string
    field :status, :string, default: "pending"
    field :delivery, :string
    field :items, {:array, :map}, default: []
    field :currency, :string
    field :shipping_cents, :integer, default: 0
    field :total_cents, :integer
    field :refunded_cents, :integer, default: 0
    # From here on what the customer told Stripe; empty until it is paid.
    field :name, :string
    field :email, :string
    field :phone, :string
    field :address, :map
    field :account_id, :string
    field :checkout_id, :string
    field :payment_id, :string
    # Changes every day and can't be traced back; only limits how much one visitor
    # can have reserved.
    field :visitor_hash, :binary
    field :paid_at, :utc_datetime
    field :fulfilled_at, :utc_datetime
    timestamps(type: :utc_datetime)
  end
end
