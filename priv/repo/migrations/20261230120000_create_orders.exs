defmodule Masthead.Repo.Migrations.CreateOrders do
  use Ecto.Migration

  def change do
    alter table(:products) do
      # nil: not counted.
      add :stock, :integer
    end

    create constraint(:products, :stock_not_negative, check: "stock >= 0")

    create table(:orders) do
      add :site_id, references(:sites, on_delete: :delete_all), null: false
      add :number, :integer, null: false
      # The customer's key to the order's page.
      add :token, :string, null: false
      add :status, :string, null: false, default: "pending"
      add :delivery, :string, null: false
      add :items, :map, null: false, default: fragment("'[]'::jsonb")
      add :currency, :string, null: false
      add :shipping_cents, :integer, null: false, default: 0
      add :total_cents, :integer, null: false
      add :refunded_cents, :integer, null: false, default: 0
      add :name, :string
      add :email, :string
      add :phone, :string
      add :address, :map
      add :account_id, :string, null: false
      add :checkout_id, :string
      add :payment_id, :string
      add :visitor_hash, :binary
      add :paid_at, :utc_datetime
      add :fulfilled_at, :utc_datetime
      timestamps(type: :utc_datetime)
    end

    create unique_index(:orders, [:site_id, :number])
    create unique_index(:orders, [:token])
    create index(:orders, [:site_id, :status])
    create index(:orders, [:payment_id])
  end
end
