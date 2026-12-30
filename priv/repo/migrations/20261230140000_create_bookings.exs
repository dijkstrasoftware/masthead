defmodule Masthead.Repo.Migrations.CreateBookings do
  use Ecto.Migration

  def change do
    create table(:booking_services) do
      add :site_id, references(:sites, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :description, :text, null: false, default: ""
      add :minutes, :integer, null: false
      timestamps(type: :utc_datetime)
    end

    create index(:booking_services, [:site_id])

    create table(:bookings) do
      add :site_id, references(:sites, on_delete: :delete_all), null: false
      add :service_id, references(:booking_services, on_delete: :nilify_all)
      add :service_name, :string, null: false
      # The customer's key to the booking's page.
      add :token, :string, null: false
      add :status, :string, null: false, default: "booked"
      add :starts_at, :utc_datetime, null: false
      add :ends_at, :utc_datetime, null: false
      # What the clock on the site's wall says then.
      add :local_start, :naive_datetime, null: false
      add :name, :string, null: false
      add :email, :string, null: false
      add :phone, :string, null: false, default: ""
      add :note, :text, null: false, default: ""
      add :visitor_hash, :binary
      timestamps(type: :utc_datetime)
    end

    create unique_index(:bookings, [:token])
    create index(:bookings, [:site_id, :starts_at])
  end
end
