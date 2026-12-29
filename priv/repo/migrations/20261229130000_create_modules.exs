defmodule Masthead.Repo.Migrations.CreateModules do
  use Ecto.Migration

  def up do
    alter table(:sites) do
      # The subscription the license is a line on; nil when it isn't billed.
      add :license_subscription_id, :string
    end

    execute """
    UPDATE sites SET license_subscription_id = payment_subscription_id
    WHERE license_status IN ('active', 'canceling', 'past_due')
    """

    create table(:site_modules) do
      add :site_id, references(:sites, on_delete: :delete_all), null: false
      add :module, :string, null: false
      add :status, :string, null: false
      add :plan, :string
      add :expires_at, :utc_datetime
      add :subscription_id, :string
      add :settings, :map, null: false, default: %{}
      timestamps(type: :utc_datetime)
    end

    create unique_index(:site_modules, [:site_id, :module])

    create table(:site_module_events) do
      add :site_id, references(:sites, on_delete: :delete_all), null: false
      add :module, :string, null: false
      add :kind, :string, null: false
      add :plan, :string
      add :amount_cents, :integer
      add :currency, :string
      add :expires_at, :utc_datetime
      add :occurred_at, :utc_datetime, null: false
    end

    create index(:site_module_events, [:site_id, :module])

    create table(:module_usage, primary_key: false) do
      add :site_id, references(:sites, on_delete: :delete_all), primary_key: true
      add :module, :string, primary_key: true
      add :month, :date, primary_key: true
      add :count, :integer, null: false, default: 0
    end

    create table(:forms) do
      add :site_id, references(:sites, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :slug, :string, null: false
      add :intro, :text, null: false, default: ""
      add :button_label, :string, null: false, default: "Send"
      add :success_message, :text, null: false, default: "Thank you, your message was sent."
      add :notify, :boolean, null: false, default: true
      add :fields, :map, null: false, default: fragment("'[]'::jsonb")
      timestamps(type: :utc_datetime)
    end

    create unique_index(:forms, [:site_id, :slug])

    create table(:form_messages) do
      add :form_id, references(:forms, on_delete: :delete_all), null: false
      add :answers, :map, null: false, default: fragment("'[]'::jsonb")
      add :sender_hash, :binary
      add :read_at, :utc_datetime
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:form_messages, [:form_id, :inserted_at])

    create table(:products) do
      add :site_id, references(:sites, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :slug, :string, null: false
      add :summary, :string, null: false, default: ""
      add :description, :text, null: false, default: ""
      add :price_cents, :integer
      add :category, :string, null: false, default: ""
      add :image_ids, {:array, :bigint}, null: false, default: []
      add :available, :boolean, null: false, default: true
      add :published, :boolean, null: false, default: false
      add :position, :integer, null: false, default: 0
      timestamps(type: :utc_datetime)
    end

    create unique_index(:products, [:site_id, :slug])
  end

  def down do
    drop table(:products)
    drop table(:form_messages)
    drop table(:forms)
    drop table(:module_usage)
    drop table(:site_module_events)
    drop table(:site_modules)

    alter table(:sites) do
      remove :license_subscription_id
    end
  end
end
