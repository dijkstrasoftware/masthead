defmodule Masthead.Repo.Migrations.AddServiceOptions do
  use Ecto.Migration

  def change do
    alter table(:booking_services) do
      add :service_options, :map, null: false, default: %{}
    end
  end
end
