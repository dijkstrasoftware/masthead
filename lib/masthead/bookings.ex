defmodule Masthead.Bookings do
  @moduledoc """
  The Bookings module: services visitors can book a time for, in the site's own hours.

  A site has one calendar: whatever the service, one appointment at a time.

  Hours are by the clock on the wall, in the site's time zone, while a booking is a moment.
  Postgres knows the time zones, summer time included, so it does the conversion
  (`moments/2`) and the app needs no time zone database of its own.
  """
  import Ecto.Query

  alias Masthead.Accounts.{User, UserNotifier}
  alias Masthead.Bookings.{Booking, Hours, Service}
  alias Masthead.{Modules, Repo, Sites}
  alias Masthead.Sites.Site
  alias Masthead.Workers.BookingReminder

  @days ~w(1 2 3 4 5 6 7)
  @defaults %{
    "email" => "",
    "timezone" => "Europe/Amsterdam",
    # By day of the week, 1 being Monday.
    "hours" => Map.new(@days, &{&1, if(&1 in ~w(6 7), do: "", else: "09:00-17:00")}),
    "days_off" => [],
    "notice_hours" => 12,
    "days_ahead" => 60
  }
  # What a visitor fills in. The labels are messages of `Masthead.Themes.Messages`.
  @fields [
    %{name: "name", label: "name", type: "text", required: true},
    %{name: "email", label: "email_label", type: "email", required: true},
    %{name: "phone", label: "phone", type: "tel", required: false},
    %{name: "note", label: "note", type: "textarea", required: false}
  ]
  # Per visitor per day. Each booking sends an email to an address they typed.
  @max_a_day 5

  @doc "What someone who books fills in."
  def fields, do: @fields

  # ---- settings ----

  def settings(%Site{} = site) do
    case Modules.fetch(site, "bookings") do
      nil -> @defaults
      row -> Map.merge(@defaults, row.settings)
    end
  end

  @doc "Changes the settings given. `{:error, errors}` has a message per setting, and changes nothing."
  def update_settings(%Site{} = site, params) do
    checked = for {key, value} <- Map.take(params, Map.keys(@defaults)), do: check(key, value)
    errors = for {:error, key, message} <- checked, into: %{}, do: {key, message}
    values = for {:ok, key, value} <- checked, into: %{}, do: {key, value}

    if errors == %{},
      do: Modules.put_settings(site, "bookings", values),
      else: {:error, errors}
  end

  defp check("email", email) when is_binary(email) do
    email = String.trim(email)

    if email == "" or email =~ ~r/^[^\s@<>,;]+@[^\s@<>,;]+\.[^\s@<>,;]+$/,
      do: {:ok, "email", email},
      else: {:error, "email", "This doesn't look like an email address."}
  end

  defp check("timezone", zone) do
    if zone in timezones(),
      do: {:ok, "timezone", zone},
      else: {:error, "timezone", "Choose a time zone, such as Europe/Amsterdam."}
  end

  defp check("hours", %{} = hours) do
    parsed = Map.new(@days, &{&1, Hours.parse(Map.get(hours, &1, ""))})
    wrong = for day <- @days, parsed[day] == :error, do: day_name(day)

    if wrong == [],
      do:
        {:ok, "hours", Map.new(parsed, fn {day, {:ok, spans}} -> {day, Hours.to_text(spans)} end)},
      else:
        {:error, "hours", "Should look like 9:00-12:00, 13:00-17:00: #{Enum.join(wrong, ", ")}."}
  end

  defp check("days_off", dates) when is_list(dates) do
    parsed = Enum.map(dates, &Date.from_iso8601(to_string(&1)))

    if Enum.all?(parsed, &match?({:ok, _}, &1)),
      do: {:ok, "days_off", dates |> Enum.uniq() |> Enum.sort()},
      else: {:error, "days_off", "Should be dates such as 2027-12-25."}
  end

  defp check(key, number) when key in ~w(notice_hours days_ahead) do
    limits = %{"notice_hours" => 0..720, "days_ahead" => 1..365}[key]

    if is_integer(number) and number in limits,
      do: {:ok, key, number},
      else: {:error, key, "Should be a number from #{limits.first} to #{limits.last}."}
  end

  defp check(key, _value), do: {:error, key, "This isn't right."}

  def day_name(day),
    do:
      Enum.at(
        ~w(Monday Tuesday Wednesday Thursday Friday Saturday Sunday),
        String.to_integer(day) - 1
      )

  def days, do: @days

  @doc "The names of places, as Postgres knows them."
  def timezones do
    Repo.all(
      from z in "pg_timezone_names",
        where:
          fragment(
            "? ~ ?",
            z.name,
            "^(Africa|America|Asia|Atlantic|Australia|Europe|Indian|Pacific)/"
          ),
        order_by: z.name,
        select: z.name
    )
  end

  @doc "What still has to be done before visitors can book, as sentences."
  def missing(%Site{} = site) do
    settings = settings(site)

    [
      {list_services(site.id) != [], "Add something that can be booked."},
      {Enum.any?(Map.values(settings["hours"]), &(&1 != "")), "Set the hours you are open."},
      {settings["email"] != "", "Set an email address customers can reach you at."}
    ]
    |> Enum.reject(&elem(&1, 0))
    |> Enum.map(&elem(&1, 1))
  end

  def open?(%Site{} = site), do: Modules.on?(site, "bookings") and missing(site) == []

  # ---- services ----

  def list_services(site_id),
    do: Repo.all(from s in Service, where: s.site_id == ^site_id, order_by: [s.name, s.id])

  def get_service(site_id, id), do: Repo.get_by(Service, site_id: site_id, id: id)
  def change_service(service, attrs \\ %{}), do: Service.changeset(service, attrs)

  def create_service(%Site{id: site_id}, attrs),
    do: %Service{site_id: site_id} |> Service.changeset(attrs) |> Repo.insert()

  def update_service(%Service{} = service, attrs),
    do: service |> Service.changeset(attrs) |> Repo.update()

  @doc "Deletes a service. Appointments made for it stay."
  def delete_service(%Service{} = service), do: Repo.delete(service)

  # ---- free times ----

  @doc "The date it is now where the site is."
  def today(settings), do: settings |> local_now() |> NaiveDateTime.to_date()

  defp local_now(settings) do
    [zone, now] = [settings["timezone"], DateTime.utc_now(:second)]

    Repo.one!(
      from s in fragment("(SELECT ?::timestamptz AT TIME ZONE ? AS t)", ^now, ^zone),
        select: type(s.t, :naive_datetime)
    )
  end

  @doc """
  The times `service` can start, by the clock on the site's wall, as `[{date, times}]`:
  `days` days from `from`, without the days that have none.
  """
  def free_times(%Site{} = site, %Service{} = service, %Date{} = from, days) do
    settings = settings(site)
    today = today(settings)
    first = Enum.max([from, today], Date)
    last = Enum.min([Date.add(from, days - 1), Date.add(today, settings["days_ahead"])], Date)

    Date.range(first, last, 1)
    |> Enum.flat_map(&starts(&1, service, settings))
    |> moments(settings["timezone"])
    |> Enum.filter(&far_enough?(&1, settings))
    |> without_taken(site.id, service.minutes)
    |> Enum.map(&elem(&1, 0))
    |> Enum.group_by(&NaiveDateTime.to_date/1)
    |> Enum.sort_by(&elem(&1, 0), Date)
  end

  defp starts(date, service, settings) do
    {:ok, spans} = Hours.parse(settings["hours"][to_string(Date.day_of_week(date))] || "")

    if Date.to_iso8601(date) in settings["days_off"],
      do: [],
      else: Hours.starts(spans, date, service.minutes)
  end

  # Wall clock times with the moments they are. A time that summer time skips would become
  # a later one, which is a start of its own already, so it is left out.
  defp moments([], _zone), do: []

  defp moments(locals, zone) do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT t, t AT TIME ZONE $2 FROM unnest($1::timestamp[]) WITH ORDINALITY AS u(t, n)
        WHERE (t AT TIME ZONE $2) AT TIME ZONE $2 = t ORDER BY n
        """,
        [locals, zone]
      )

    for [local, moment] <- rows,
        do: {NaiveDateTime.truncate(local, :second), DateTime.truncate(moment, :second)}
  end

  defp far_enough?({_local, moment}, settings) do
    earliest = DateTime.add(DateTime.utc_now(), settings["notice_hours"], :hour)
    DateTime.compare(moment, earliest) != :lt
  end

  defp without_taken([], _site_id, _minutes), do: []

  defp without_taken(times, site_id, minutes) do
    {_, first} = hd(times)
    {_, last} = List.last(times)
    taken = taken(site_id, first, DateTime.add(last, minutes, :minute))
    Enum.reject(times, fn {_local, start} -> taken?(start, minutes, taken) end)
  end

  defp taken(site_id, from, until) do
    Repo.all(
      from b in Booking,
        where: b.site_id == ^site_id and b.status == "booked",
        where: b.starts_at < ^until and b.ends_at > ^from,
        select: {b.starts_at, b.ends_at}
    )
  end

  defp taken?(start, minutes, taken) do
    ending = DateTime.add(start, minutes, :minute)
    Enum.any?(taken, fn {a, b} -> DateTime.before?(start, b) and DateTime.after?(ending, a) end)
  end

  # ---- booking ----

  @doc """
  Books `service` at `local_start`, for what a visitor filled in.

  `{:error, errors}` has a code of `Masthead.Themes.Messages` per field, `{:error, :taken}` means that the time isn't
  free (any more), and `{:error, :too_many}` that this visitor booked a lot today.
  """
  def book(
        %Site{} = site,
        %Service{} = service,
        %NaiveDateTime{} = local_start,
        params,
        visitor_hash
      ) do
    booking = %Booking{
      site_id: site.id,
      service_id: service.id,
      service_name: service.name,
      local_start: local_start,
      token: Base.url_encode64(:crypto.strong_rand_bytes(24), padding: false),
      visitor_hash: visitor_hash
    }

    changeset = Booking.changeset(booking, params)

    cond do
      not changeset.valid? -> {:error, messages(changeset)}
      booked_today(site.id, visitor_hash) >= @max_a_day -> {:error, :too_many}
      true -> store(site, service, changeset)
    end
  end

  defp messages(changeset),
    do: Map.new(changeset.errors, fn {field, {message, _}} -> {to_string(field), message} end)

  # The hash is another one tomorrow.
  defp booked_today(site_id, visitor_hash) do
    query = from b in Booking, where: b.site_id == ^site_id and b.visitor_hash == ^visitor_hash
    Repo.aggregate(query, :count)
  end

  defp store(site, service, changeset) do
    with {:ok, booking} <- Repo.transact(fn -> insert(site, service, changeset) end) do
      tell_booked(site, booking)
      {:ok, booking}
    end
  end

  defp insert(site, service, changeset) do
    # One at a time per site, so that no two can take the same time.
    Repo.one!(from s in Site, where: s.id == ^site.id, select: s.id, lock: "FOR UPDATE")
    local_start = changeset.data.local_start

    if free?(site, service, local_start),
      do: changeset |> put_moments(site, service, local_start) |> Repo.insert(),
      else: {:error, :taken}
  end

  @doc "Whether `service` can start at `local_start`, by the clock on the site's wall."
  def free?(site, service, local_start) do
    date = NaiveDateTime.to_date(local_start)

    site
    |> free_times(service, date, 1)
    |> Enum.any?(fn {_date, times} -> local_start in times end)
  end

  defp put_moments(changeset, site, service, local_start) do
    [{_local, starts_at}] = moments([local_start], settings(site)["timezone"])
    ends_at = DateTime.add(starts_at, service.minutes, :minute)
    Ecto.Changeset.change(changeset, starts_at: starts_at, ends_at: ends_at)
  end

  defp tell_booked(site, booking) do
    settings = settings(site)
    UserNotifier.deliver_booking(:booked, booking, site, settings, url(site, booking))
    BookingReminder.schedule(booking)
    tell_members(site, booking, :booked)
  end

  defp tell_members(site, booking, what) do
    for member <- Sites.list_members(site),
        User.confirmed?(member),
        do: UserNotifier.deliver_booking_news(what, member, site, booking)
  end

  @doc "The page where a customer sees or cancels a booking."
  def url(site, booking), do: "#{Sites.public_url(site)}/bookings/#{booking.token}"

  # ---- afterwards ----

  @doc "`:upcoming` appointments, the next one first, or `:past` and cancelled ones, the last one first."
  def list(site_id, which, limit \\ 200)

  def list(site_id, :upcoming, limit) do
    site_id |> upcoming() |> order_by([b], [b.starts_at, b.id]) |> limit(^limit) |> Repo.all()
  end

  def list(site_id, :past, limit) do
    now = DateTime.utc_now()

    Repo.all(
      from b in Booking,
        where: b.site_id == ^site_id and (b.ends_at <= ^now or b.status == "canceled"),
        order_by: [desc: b.starts_at, desc: b.id],
        limit: ^limit
    )
  end

  def count_upcoming(site_id), do: site_id |> upcoming() |> Repo.aggregate(:count)

  defp upcoming(site_id) do
    now = DateTime.utc_now()
    from b in Booking, where: b.site_id == ^site_id and b.ends_at > ^now and b.status == "booked"
  end

  def get!(site_id, id), do: Repo.get_by!(Booking, site_id: site_id, id: id)
  def get_by_token(site_id, token), do: Repo.get_by(Booking, site_id: site_id, token: token)

  @doc "Whether it is still to come, and so can be cancelled."
  def upcoming?(%Booking{status: status, starts_at: at}),
    do: status == "booked" and DateTime.after?(at, DateTime.utc_now())

  @doc "Cancels an appointment that is still to come, for the `:customer` or an `:owner`, and tells the other."
  def cancel(%Site{} = site, %Booking{} = booking, by) when by in [:customer, :owner] do
    # Only the first of two clicks finds it booked.
    query = from b in Booking, where: b.id == ^booking.id and b.status == "booked"
    upcoming? = upcoming?(booking)
    count = if upcoming?, do: elem(Repo.update_all(query, set: [status: "canceled"]), 0), else: 0
    booking = Repo.reload!(booking)

    if count == 1, do: tell_canceled(site, booking, by)

    if upcoming?,
      do: {:ok, booking},
      else: {:error, "This appointment can't be cancelled any more."}
  end

  defp tell_canceled(site, booking, by) do
    UserNotifier.deliver_booking(
      {:canceled, by},
      booking,
      site,
      settings(site),
      url(site, booking)
    )

    if by == :customer, do: tell_members(site, booking, :canceled)
  end

  @doc "Deletes an appointment that is over or cancelled, with the customer's details."
  def delete(%Booking{} = booking) do
    if upcoming?(booking),
      do: {:error, "Cancel this appointment first."},
      else: Repo.delete(booking)
  end

  @doc "Reminds the customer the day before, unless it was cancelled or moved out of reach."
  def remind(id) do
    booking = Repo.get(Booking, id)
    if booking && upcoming?(booking), do: remind_customer(booking), else: :ok
  end

  defp remind_customer(booking) do
    site = Repo.get!(Site, booking.site_id)
    UserNotifier.deliver_booking(:reminder, booking, site, settings(site), url(site, booking))
    :ok
  end

  @doc "An appointment as a calendar file."
  def to_ics(%Booking{} = booking, %Site{} = site) do
    [
      "BEGIN:VCALENDAR",
      "VERSION:2.0",
      "PRODID:-//Masthead//Bookings//EN",
      "BEGIN:VEVENT",
      "UID:booking-#{booking.id}@#{URI.parse(Sites.public_url(site)).host}",
      "DTSTAMP:#{ics_time(booking.inserted_at)}",
      "DTSTART:#{ics_time(booking.starts_at)}",
      "DTEND:#{ics_time(booking.ends_at)}",
      "SUMMARY:#{ics_text("#{booking.service_name}, #{site.name}")}",
      "END:VEVENT",
      "END:VCALENDAR",
      ""
    ]
    |> Enum.join("\r\n")
  end

  defp ics_time(at), do: Calendar.strftime(at, "%Y%m%dT%H%M%SZ")

  defp ics_text(text) do
    text |> String.replace(~r/[\r\n]+/, " ") |> String.replace(["\\", ";", ","], &("\\" <> &1))
  end
end
