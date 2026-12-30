defmodule Masthead.Bookings.Booking do
  @moduledoc "A customer's appointment: `booked` or `canceled`."
  use Ecto.Schema
  import Ecto.Changeset

  schema "bookings" do
    belongs_to :site, Masthead.Sites.Site
    belongs_to :service, Masthead.Bookings.Service
    # A copy, so that it stays true when the service changes or goes.
    field :service_name, :string
    field :token, :string
    field :status, :string, default: "booked"
    field :starts_at, :utc_datetime
    field :ends_at, :utc_datetime
    field :local_start, :naive_datetime
    field :name, :string
    field :email, :string
    field :phone, :string, default: ""
    field :note, :string, default: ""
    # Changes every day and can't be traced back; only limits how much one visitor books.
    field :visitor_hash, :binary
    timestamps(type: :utc_datetime)
  end

  @doc "What the customer fills in."
  def changeset(booking, attrs) do
    booking
    |> cast(attrs, [:name, :email, :phone, :note])
    |> validate_required([:name, :email], message: "Please fill this in.")
    |> validate_format(:email, ~r/^[^\s@<>,;]+@[^\s@<>,;]+\.[^\s@<>,;]+$/,
      message: "This doesn't look like an email address."
    )
    |> validate_length(:name, max: 150, message: "This is too long.")
    |> validate_length(:email, max: 200, message: "This is too long.")
    |> validate_length(:phone, max: 50, message: "This is too long.")
    |> validate_length(:note, max: 2000, message: "This is too long.")
    |> update_change(:phone, &(&1 || ""))
    |> update_change(:note, &(&1 || ""))
  end
end
