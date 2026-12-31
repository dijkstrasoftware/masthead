defmodule Masthead.Workers.BookingReminder do
  @moduledoc "Reminds a customer of an appointment, a day before it."
  use Oban.Worker, queue: :mailers, max_attempts: 5

  alias Masthead.Bookings
  alias Masthead.Bookings.Booking

  @doc "Someone who books for within two days doesn't need reminding."
  def schedule(%Booking{} = booking) do
    if DateTime.diff(booking.starts_at, DateTime.utc_now(), :hour) >= 48 do
      %{booking_id: booking.id}
      |> new(scheduled_at: DateTime.add(booking.starts_at, -24, :hour))
      |> Oban.insert!()
    end
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"booking_id" => id}}), do: Bookings.remind(id)
end
