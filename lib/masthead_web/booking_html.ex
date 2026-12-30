defmodule MastheadWeb.BookingHTML do
  @moduledoc "What Bookings looks like on the public site. See `MastheadWeb.ModuleHTML`."
  use Phoenix.Component

  import MastheadWeb.ModuleHTML, only: [styles: 1]
  alias Masthead.Accounts.UserNotifier

  attr :services, :list, required: true

  def services(assigns) do
    ~H"""
    <.styles />
    <ul class="mh-lines mh-services">
      <li :for={service <- @services}>
        <span>
          <strong>{service.name}</strong>
          <span class="mh-summary">{duration(service.minutes)}</span>
          <span :if={service.description != ""}><br />{service.description}</span>
        </span>
        <a
          class="mh-button"
          href={"/book/#{service.id}"}
          aria-label={"Choose a time for " <> service.name}
        >
          Choose a time
        </a>
      </li>
    </ul>
    <p :if={@services == []}>Nothing can be booked at the moment.</p>
    """
  end

  defp duration(minutes) when minutes < 60, do: "#{minutes} minutes"

  defp duration(minutes) do
    case {div(minutes, 60), rem(minutes, 60)} do
      {1, 0} -> "1 hour"
      {hours, 0} -> "#{hours} hours"
      {hours, rest} -> "#{hours} h #{rest} min"
    end
  end

  attr :service, :map, required: true
  attr :days, :list, required: true
  attr :from, :any, required: true
  attr :earlier, :any, default: nil
  attr :later, :any, default: nil
  attr :timezone, :string, required: true
  attr :problem, :string, default: nil

  def times(assigns) do
    ~H"""
    <.styles />
    <div class="mh-shop mh-times">
      <p :if={@problem} class="mh-note mh-error" role="alert">{@problem}</p>
      <p>{@service.description} <span class="mh-summary">{duration(@service.minutes)}</span></p>
      <section :for={{date, times} <- @days}>
        <h2 class="mh-day">{Calendar.strftime(date, "%A %-d %B")}</h2>
        <p class="mh-slots">
          <a
            :for={time <- times}
            class="mh-slot"
            href={"/book/#{@service.id}?at=" <> NaiveDateTime.to_iso8601(time)}
            rel="nofollow"
          >
            {Calendar.strftime(time, "%H:%M")}
          </a>
        </p>
      </section>
      <p :if={@days == []}>There is no time free in these two weeks.</p>
      <p class="mh-buy">
        <a :if={@earlier} href={"/book/#{@service.id}?from=#{@earlier}"} rel="nofollow">Earlier</a>
        <a :if={@later} href={"/book/#{@service.id}?from=#{@later}"} rel="nofollow">Later</a>
      </p>
      <p class="mh-summary">Times are in {@timezone}.</p>
    </div>
    """
  end

  attr :service, :map, required: true
  attr :at, :any, required: true
  attr :token, :string, required: true
  attr :values, :map, default: %{}
  attr :errors, :map, default: %{}
  attr :problem, :string, default: nil

  def form(assigns) do
    ~H"""
    <.styles />
    <form class="mh-form" method="post" action={"/book/#{@service.id}"}>
      <p :if={@problem} class="mh-note mh-error" role="alert">{@problem}</p>
      <p>
        <strong>{UserNotifier.booking_time(%{local_start: @at})}</strong>, {duration(@service.minutes)}.
        <a href={"/book/#{@service.id}?from=#{NaiveDateTime.to_date(@at)}"}>Choose another time</a>
      </p>
      <input type="hidden" name="at" value={NaiveDateTime.to_iso8601(@at)} />
      <input type="hidden" name="token" value={@token} />
      <div class="mh-hidden" aria-hidden="true">
        <label>
          Leave this empty <input type="text" name="website" tabindex="-1" autocomplete="off" />
        </label>
      </div>
      <.field name="name" label="Name" autocomplete="name" values={@values} errors={@errors} required />
      <.field
        name="email"
        label="Email"
        type="email"
        autocomplete="email"
        values={@values}
        errors={@errors}
        required
      />
      <.field
        name="phone"
        label="Phone"
        type="tel"
        autocomplete="tel"
        values={@values}
        errors={@errors}
      />
      <div class="mh-field">
        <label for="booking-note">Anything we should know?</label>
        <textarea id="booking-note" name="note" maxlength="2000" phx-no-format>{"\n" <> (@values["note"] || "")}</textarea>
        <p :if={@errors["note"]} class="mh-error">{@errors["note"]}</p>
      </div>
      <button type="submit" class="mh-button">Book this time</button>
    </form>
    """
  end

  attr :name, :string, required: true
  attr :label, :string, required: true
  attr :type, :string, default: "text"
  attr :autocomplete, :string, required: true
  attr :required, :boolean, default: false
  attr :values, :map, required: true
  attr :errors, :map, required: true

  defp field(assigns) do
    ~H"""
    <div class="mh-field">
      <label for={"booking-" <> @name}>
        {@label}<span :if={@required} aria-hidden="true"> *</span>
      </label>
      <input
        type={@type}
        id={"booking-" <> @name}
        name={@name}
        value={@values[@name]}
        maxlength="200"
        autocomplete={@autocomplete}
        required={@required}
      />
      <p :if={@errors[@name]} class="mh-error">{@errors[@name]}</p>
    </div>
    """
  end

  attr :booking, :map, required: true
  attr :upcoming?, :boolean, required: true
  attr :contact, :string, required: true

  # Whoever has the address of this page sees it, so it doesn't say who the customer is.
  def booking(assigns) do
    ~H"""
    <.styles />
    <div class="mh-shop mh-booking">
      <p class="mh-note" role="status">{state(@booking, @upcoming?)}</p>
      <p>
        <strong>{@booking.service_name}</strong> <br />{UserNotifier.booking_time(@booking)}
      </p>
      <form
        :if={@upcoming?}
        class="mh-buy"
        method="post"
        action={"/bookings/#{@booking.token}/cancel"}
      >
        <a class="mh-button" href={"/bookings/#{@booking.token}/calendar"}>Add to my calendar</a>
        <button type="submit" class="mh-plain-button">Cancel this appointment</button>
      </form>
      <p :if={@contact != ""}>
        Questions? Write to <a href={"mailto:" <> @contact}>{@contact}</a>.
      </p>
      <p><a href="/book">Book another appointment</a></p>
    </div>
    """
  end

  defp state(%{status: "canceled"}, _upcoming?), do: "This appointment is cancelled."

  defp state(_booking, true),
    do: "Your appointment is booked. We have sent you an email about it."

  defp state(_booking, false), do: "This appointment is over."
end
