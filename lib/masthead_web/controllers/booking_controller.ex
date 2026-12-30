defmodule MastheadWeb.BookingController do
  @moduledoc "Booking an appointment on a site: what, when, who, and the appointment's own page."
  use MastheadWeb, :controller

  alias Masthead.{Bookings, Content}
  alias MastheadWeb.{BookingHTML, ModuleContent, ModuleHTML, ModulePage, ViewTracker}

  @days 14
  @taken "Sorry, that time isn't free any more. Please choose another."

  plug :require_open when action in [:index, :service, :book]
  plug :keep_private when action in [:show, :cancel, :calendar]

  defp require_open(conn, _opts) do
    if Bookings.open?(conn.assigns.current_site),
      do: conn,
      else: conn |> ModulePage.hand_over("book") |> halt()
  end

  defp keep_private(conn, _opts) do
    conn
    |> put_resp_header("cache-control", "private, no-store")
    |> put_resp_header("x-robots-tag", "noindex")
    |> put_resp_header("referrer-policy", "same-origin")
  end

  # ---- what ----

  # A page the owner made at `/book` keeps that address.
  def index(conn, _params) do
    site = conn.assigns.current_site

    if Content.get_published_page_by_slug(site.id, "book"),
      do: ModulePage.hand_over(conn, "book"),
      else:
        ModulePage.show(
          conn,
          Bookings.settings(site)["title"],
          "book",
          ModuleContent.services_html(site)
        )
  end

  # ---- when ----

  def service(conn, %{"service" => id} = params) do
    case find(conn, id) do
      nil -> ModulePage.hand_over(conn, "book/service")
      service -> show_service(conn, service, params)
    end
  end

  defp find(conn, id) do
    with {id, ""} when id in 1..9_223_372_036_854_775_807 <- Integer.parse(id),
         do: Bookings.get_service(conn.assigns.current_site.id, id),
         else: (_ -> nil)
  end

  defp show_service(conn, service, %{"at" => at}) do
    case chosen(conn, service, at) do
      {:ok, at} -> show_form(conn, service, at)
      :error -> show_times(conn, service, nil, @taken)
    end
  end

  defp show_service(conn, service, params), do: show_times(conn, service, params["from"], nil)

  defp chosen(conn, service, at) do
    with {:ok, at} <- parse(at),
         true <- Bookings.free?(conn.assigns.current_site, service, at),
         do: {:ok, at},
         else: (_ -> :error)
  end

  # Years that Postgres has too.
  defp parse(text) when is_binary(text) do
    case NaiveDateTime.from_iso8601(text) do
      {:ok, %{year: year} = at} when year in 2000..2200 ->
        {:ok, NaiveDateTime.truncate(at, :second)}

      _ ->
        :error
    end
  end

  defp parse(_other), do: :error

  defp show_times(conn, service, from, problem) do
    site = conn.assigns.current_site
    settings = Bookings.settings(site)
    today = Bookings.today(settings)
    from = start_date(from, today)
    [earlier, later] = [Date.add(from, -@days), Date.add(from, @days)]
    last = Date.add(today, settings["days_ahead"])

    body =
      BookingHTML.times(%{
        __changed__: nil,
        service: service,
        days: Bookings.free_times(site, service, from, @days),
        from: from,
        earlier: if(Date.after?(from, today), do: Enum.max([earlier, today], Date)),
        later: if(not Date.after?(later, last), do: later),
        timezone: settings["timezone"],
        problem: problem
      })

    ModulePage.show(conn, service.name, "book/service", ModuleHTML.to_html(body),
      track: problem == nil
    )
  end

  defp start_date(text, today) when is_binary(text) do
    case Date.from_iso8601(text) do
      {:ok, %{year: year} = date} when year in 2000..2200 -> Enum.max([date, today], Date)
      _ -> today
    end
  end

  defp start_date(_none, today), do: today

  # ---- who ----

  defp show_form(conn, service, at, assigns \\ %{}) do
    body =
      %{
        __changed__: nil,
        service: service,
        at: at,
        token: ModuleContent.token(as_form(service)),
        values: %{},
        errors: %{},
        problem: nil
      }
      |> Map.merge(assigns)
      |> BookingHTML.form()

    ModulePage.show(conn, service.name, "book/service", ModuleHTML.to_html(body), track: false)
  end

  # The token against bots is that of forms; this keeps the two apart.
  defp as_form(service), do: %{id: {"booking", service.id}}

  def book(conn, %{"service" => id} = params) do
    service = find(conn, id)
    at = parse(params["at"])

    cond do
      service == nil ->
        ModulePage.hand_over(conn, "book/service")

      at == :error ->
        conn |> put_status(:unprocessable_entity) |> show_times(service, nil, @taken)

      true ->
        take_in(conn, service, elem(at, 1), params)
    end
  end

  defp take_in(conn, service, at, params) do
    cond do
      # Only a bot fills in what nobody can see.
      params["website"] not in [nil, ""] ->
        redirect(conn, to: "/book")

      not ModuleContent.valid_token?(as_form(service), text(params["token"])) ->
        retry(conn, service, at, params, "Please check your details and book again.")

      true ->
        store(conn, service, at, params)
    end
  end

  defp store(conn, service, at, params) do
    site = conn.assigns.current_site
    answers = Map.take(params, ~w(name email phone note))

    case Bookings.book(site, service, at, answers, ViewTracker.visitor_hash(conn, site.id)) do
      {:ok, booking} ->
        redirect(conn, to: "/bookings/" <> booking.token)

      {:error, :taken} ->
        conn
        |> put_status(:conflict)
        |> show_times(service, to_string(NaiveDateTime.to_date(at)), @taken)

      {:error, :too_many} ->
        retry(
          conn,
          service,
          at,
          params,
          "You have made several appointments today. Please get in touch instead."
        )

      {:error, errors} ->
        retry(conn, service, at, params, "Please check the marked fields.", errors)
    end
  end

  defp retry(conn, service, at, params, problem, errors \\ %{}) do
    values = Map.filter(params, fn {_key, value} -> is_binary(value) end)

    conn
    |> put_status(:unprocessable_entity)
    |> show_form(service, at, %{values: values, errors: errors, problem: problem})
  end

  # ---- the appointment ----

  # Also when the module is off by now: the appointment stands.
  def show(conn, params), do: with_booking(conn, params, &show_booking/2)

  def cancel(conn, params), do: with_booking(conn, params, &cancel_booking/2)

  def calendar(conn, params), do: with_booking(conn, params, &send_calendar/2)

  defp with_booking(conn, %{"token" => token}, fun) do
    case Bookings.get_by_token(conn.assigns.current_site.id, token) do
      nil -> ModulePage.hand_over(conn, "bookings")
      booking -> fun.(conn, booking)
    end
  end

  defp show_booking(conn, booking) do
    body =
      BookingHTML.booking(%{
        __changed__: nil,
        booking: booking,
        upcoming?: Bookings.upcoming?(booking),
        contact: Bookings.settings(conn.assigns.current_site)["email"]
      })

    ModulePage.show(conn, "Your appointment", "bookings", ModuleHTML.to_html(body), track: false)
  end

  defp cancel_booking(conn, booking) do
    Bookings.cancel(conn.assigns.current_site, booking, :customer)
    redirect(conn, to: "/bookings/" <> booking.token)
  end

  defp send_calendar(conn, booking) do
    conn
    |> put_resp_content_type("text/calendar")
    |> put_resp_header("content-disposition", ~s(attachment; filename="appointment.ics"))
    |> send_resp(200, Bookings.to_ics(booking, conn.assigns.current_site))
  end

  defp text(value) when is_binary(value), do: value
  defp text(_value), do: ""
end
