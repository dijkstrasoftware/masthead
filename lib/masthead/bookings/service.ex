defmodule Masthead.Bookings.Service do
  @moduledoc "Something that can be booked, and how long it takes."
  use Ecto.Schema
  import Ecto.Changeset
  import Masthead.Content.ChangesetHelpers, only: [normalize_options: 2]

  schema "booking_services" do
    belongs_to :site, Masthead.Sites.Site
    field :name, :string
    field :description, :string, default: ""
    field :minutes, :integer, default: 30
    # Values for the theme's `service_options`.
    field :service_options, :map, default: %{}
    timestamps(type: :utc_datetime)
  end

  def changeset(service, attrs) do
    service
    |> cast(attrs, [:name, :description, :minutes, :service_options])
    |> normalize_options(:service_options)
    |> validate_required([:name, :minutes])
    |> validate_length(:name, max: 100)
    |> validate_length(:description, max: 500)
    |> validate_number(:minutes, greater_than_or_equal_to: 5, less_than_or_equal_to: 720)
    |> update_change(:description, &(&1 || ""))
  end
end
