defmodule MastheadWeb.BookingsTest do
  use MastheadWeb.ConnCase
  use Oban.Testing, repo: Masthead.Repo

  import Phoenix.LiveViewTest

  alias Masthead.{Accounts, Bookings, Content, Modules, Repo, Sites}
  alias Masthead.Bookings.Booking
  alias Masthead.CLI.Tools
  alias Masthead.Workers.{BookingReminder, Email}

  @all_day Map.new(1..7, &{to_string(&1), "9:00-12:00"})
  @customer %{"name" => "Robin", "email" => "robin@example.com", "note" => "<b>hi</b>"}

  setup %{conn: conn} do
    Masthead.Themes.Seed.run()
    System.put_env("FEATURES", "modules,bookings")
    on_exit(fn -> System.delete_env("FEATURES") end)

    user = new_user()
    site = new_site(user)
    {:ok, _} = Modules.gift(site, "bookings", 12)

    {:ok, _} =
      Bookings.update_settings(site, %{
        "email" => "hi@studio.test",
        "hours" => @all_day,
        "notice_hours" => 0
      })

    {:ok, service} = Bookings.create_service(site, %{"name" => "Haircut", "minutes" => 60})
    conn = conn |> Plug.Test.init_test_session(%{}) |> put_session(:user_id, user.id)
    day = site |> Bookings.settings() |> Bookings.today() |> Date.add(7)

    %{
      conn: conn,
      user: user,
      site: site,
      service: service,
      at: NaiveDateTime.new!(day, ~T[10:00:00])
    }
  end

  defp new_user do
    n = System.unique_integer([:positive])

    {:ok, user} =
      Accounts.register_user(%{"email" => "book-#{n}@example.com", "password" => "password1234"})

    user |> Ecto.Changeset.change(confirmed_at: DateTime.utc_now(:second)) |> Repo.update!()
  end

  defp new_site(user) do
    slug = "book#{System.unique_integer([:positive])}"
    {:ok, site} = Sites.create_site(%{"slug" => slug, "name" => "Studio"}, user)
    site
  end

  defp visitor(site, agent \\ "Firefox"),
    do:
      build_conn() |> Map.put(:host, "#{site.slug}.lvh.me") |> put_req_header("user-agent", agent)

  # Forms sent within two seconds of being shown are taken for a bot's.
  defp token(service, age \\ 10) do
    shown_at = System.system_time(:second) - age
    Phoenix.Token.sign(MastheadWeb.Endpoint, "module-form", {{"booking", service.id}, shown_at})
  end

  defp send_in(conn, service, at, params \\ %{}) do
    params =
      @customer
      |> Map.merge(%{"at" => NaiveDateTime.to_iso8601(at), "token" => token(service)})
      |> Map.merge(params)

    post(conn, "/book/#{service.id}", params)
  end

  defp times(site, service, date) do
    site
    |> Bookings.free_times(service, date, 1)
    |> Enum.flat_map(&elem(&1, 1))
    |> Enum.map(&Calendar.strftime(&1, "%H:%M"))
  end

  defp book(site, service, at, who \\ "someone"),
    do: Bookings.book(site, service, at, @customer, who)

  defp subjects, do: for(job <- all_enqueued(worker: Email), do: job.args["subject"])

  # ---- a visitor ----

  test "books a time, sees it, and cancels it", %{site: site, service: service, at: at} do
    assert site |> visitor() |> get("/book") |> html_response(200) =~ "Haircut"
    page = site |> visitor() |> get("/book/#{service.id}") |> html_response(200)
    assert page =~ "?at=#{NaiveDateTime.to_iso8601(at)}"
    form = site |> visitor() |> get("/book/#{service.id}?at=#{NaiveDateTime.to_iso8601(at)}")
    assert html_response(form, 200) =~ "Book this time"

    path = site |> visitor() |> send_in(service, at) |> redirected_to()
    booking = Repo.one!(Booking)
    assert path == "/bookings/" <> booking.token
    assert DateTime.diff(booking.ends_at, booking.starts_at, :minute) == 60
    assert length(subjects()) == 2

    page = site |> visitor() |> get(path) |> html_response(200)
    assert page =~ "is booked"
    refute page =~ "Robin"
    refute page =~ "robin@example.com"

    calendar = site |> visitor() |> get(path <> "/calendar")
    assert calendar.resp_body =~ "SUMMARY:Haircut\\, Studio"
    assert get_resp_header(calendar, "cache-control") == ["private, no-store"]

    for _ <- 1..2, do: site |> visitor() |> post(path <> "/cancel") |> redirected_to()
    assert Repo.reload!(booking).status == "canceled"
    assert length(subjects()) == 4
    assert "10:00" in times(site, service, NaiveDateTime.to_date(at))
  end

  test "can't take a time that is taken, closed or made up", %{
    site: site,
    service: service,
    at: at
  } do
    {:ok, _} = book(site, service, at)
    date = NaiveDateTime.to_date(at)
    assert times(site, service, date) == ~w(09:00 11:00)

    for at <- [
          at,
          NaiveDateTime.add(at, 30, :minute),
          NaiveDateTime.add(at, 5, :hour),
          NaiveDateTime.add(at, 7, :minute)
        ] do
      conn = site |> visitor() |> send_in(service, at)
      assert html_response(conn, 409) =~ "any more"
    end

    assert Repo.aggregate(Booking, :count) == 1
  end

  test "one agenda for all services, but not for all sites", %{
    user: user,
    site: site,
    service: service,
    at: at
  } do
    {:ok, short} = Bookings.create_service(site, %{"name" => "Beard", "minutes" => 30})
    {:ok, _} = book(site, service, at)
    assert {:error, :taken} = book(site, short, at)

    other = new_site(user)
    {:ok, _} = Modules.gift(other, "bookings", 12)
    {:ok, _} = Bookings.update_settings(other, %{"hours" => @all_day})
    {:ok, theirs} = Bookings.create_service(other, %{"name" => "Beard", "minutes" => 30})
    assert {:ok, booking} = book(other, theirs, at)

    assert site |> visitor() |> get("/book/#{theirs.id}") |> html_response(404)
    assert site |> visitor() |> get("/bookings/#{booking.token}") |> html_response(404)
  end

  test "says what is wrong, and keeps what was typed", %{site: site, service: service, at: at} do
    page = site |> visitor() |> send_in(service, at, %{"email" => "nope"}) |> html_response(422)
    assert page =~ "look like an email address"
    assert page =~ "&lt;b&gt;hi&lt;/b&gt;"

    assert site |> visitor() |> send_in(service, at, %{"token" => "old"}) |> html_response(422)

    too_fast = %{"token" => token(service, 0)}
    assert site |> visitor() |> send_in(service, at, too_fast) |> html_response(422)

    assert site |> visitor() |> send_in(service, at, %{"website" => "spam"}) |> redirected_to() ==
             "/book"

    assert Repo.aggregate(Booking, :count) == 0
  end

  test "survives nonsense in the address", %{site: site, service: service} do
    for query <- [
          "at=x",
          "at[]=1",
          "at=9999-01-01T10:00:00",
          "from=x",
          "from[]=1",
          "from=9999-12-31"
        ],
        do: assert(site |> visitor() |> get("/book/#{service.id}?#{query}") |> html_response(200))

    for id <- ["x", "0", "99999999999999999999"],
        do: assert(site |> visitor() |> get("/book/#{id}") |> html_response(404))
  end

  test "has a limit per visitor per day", %{site: site, service: service, at: at} do
    for day <- 0..4, do: assert({:ok, _} = book(site, service, NaiveDateTime.add(at, day, :day)))
    later = NaiveDateTime.add(at, 6, :day)
    assert {:error, :too_many} = book(site, service, later)
    assert {:ok, _} = book(site, service, later, "someone else")
  end

  # ---- time ----

  test "keeps to days off, notice and how far ahead", %{site: site, service: service, at: at} do
    date = NaiveDateTime.to_date(at)
    {:ok, _} = Bookings.update_settings(site, %{"days_off" => [Date.to_iso8601(date)]})
    assert times(site, service, date) == []
    assert times(site, service, Date.add(date, 1)) != []

    {:ok, _} = Bookings.update_settings(site, %{"notice_hours" => 24 * 10})
    assert times(site, service, Date.add(date, 1)) == []

    {:ok, _} = Bookings.update_settings(site, %{"notice_hours" => 0, "days_ahead" => 3})
    assert times(site, service, Date.add(date, 1)) == []
  end

  test "summer time", %{site: site, service: service} do
    # The next last Sunday of March, when 2:00 becomes 3:00 in Amsterdam.
    today = site |> Bookings.settings() |> Bookings.today()

    sunday =
      Enum.find(
        Date.range(Date.add(today, 1), Date.add(today, 366)),
        &(&1.month == 3 and &1.day > 24 and Date.day_of_week(&1) == 7)
      )

    {:ok, _} =
      Bookings.update_settings(site, %{
        "days_ahead" => 365,
        "hours" => %{"6" => "10-11", "7" => "1-4, 10-11"}
      })

    if Date.diff(sunday, today) <= 365 do
      assert times(site, service, sunday) == ~w(01:00 01:30 03:00 10:00)
      {:ok, before} = book(site, service, NaiveDateTime.new!(Date.add(sunday, -1), ~T[10:00:00]))
      {:ok, behind} = book(site, service, NaiveDateTime.new!(sunday, ~T[10:00:00]))
      assert [before.starts_at.hour, behind.starts_at.hour] == [9, 8]
    end
  end

  test "reminds the day before, unless cancelled", %{site: site, service: service, at: at} do
    {:ok, booking} = book(site, service, at)
    assert [job] = all_enqueued(worker: BookingReminder)
    assert DateTime.diff(booking.starts_at, job.scheduled_at, :hour) == 24

    count = length(subjects())
    assert :ok = perform_job(BookingReminder, job.args)
    assert length(subjects()) == count + 1

    {:ok, _} = Bookings.cancel(site, booking, :owner)
    count = length(subjects())
    assert :ok = perform_job(BookingReminder, job.args)
    assert length(subjects()) == count
  end

  # ---- on the site ----

  test "shows in the menu and in a page, and not when off", %{
    site: site,
    service: service,
    at: at
  } do
    {:ok, _} =
      Content.create_page(site.id, %{
        "title" => "Visit",
        "slug" => "visit",
        "body" => "Hi",
        "page_options" => %{"services" => "true"},
        "published" => true
      })

    page = site |> visitor() |> get("/visit") |> html_response(200)
    assert page =~ "/book/#{service.id}"
    assert page =~ "Book an appointment"
    {:ok, booking} = book(site, service, at)

    # Its own flag is about adding it; what a site has keeps working.
    System.put_env("FEATURES", "modules")
    refute Modules.for_sale?("bookings")
    assert Bookings.open?(site)

    System.put_env("FEATURES", "")
    page = site |> visitor() |> get("/visit") |> html_response(200)
    refute page =~ "/book/#{service.id}"
    assert site |> visitor() |> get("/book") |> html_response(404)
    assert site |> visitor() |> send_in(service, at) |> html_response(404)
    assert site |> visitor() |> get("/bookings/#{booking.token}") |> html_response(200)
  end

  # ---- the owner ----

  test "the agenda", %{conn: conn, site: site, service: service, at: at} do
    {:ok, booking} = book(site, service, at)
    {:ok, view, html} = live(conn, "/#{site.slug}/bookings")
    assert html =~ "Robin"
    assert html =~ "10:00 – 11:00"
    assert html =~ "&lt;b&gt;hi&lt;/b&gt;"

    view |> element("#booking-#{booking.id} button", "Cancel") |> render_click()
    assert Repo.reload!(booking).status == "canceled"
    assert "Studio cancelled your appointment" in subjects()

    {:ok, view, _html} = live(conn, "/#{site.slug}/bookings?show=past")
    view |> element("#booking-#{booking.id} button", "Delete") |> render_click()
    assert Repo.aggregate(Booking, :count) == 0
  end

  test "is the site's own", %{site: site} do
    stranger =
      build_conn() |> Plug.Test.init_test_session(%{}) |> put_session(:user_id, new_user().id)

    for path <- ["bookings", "bookings/settings"],
        do:
          assert({:error, {kind, _}} = live(stranger, "/#{site.slug}/#{path}")) &&
            assert(kind in [:redirect, :live_redirect])
  end

  test "services and hours", %{conn: conn, site: site} do
    {:ok, view, _html} = live(conn, "/#{site.slug}/bookings/settings")
    view |> element("button", "New service") |> render_click()

    assert view
           |> form("#service-form", service: %{name: "Colour", minutes: "2"})
           |> render_submit() =~ "greater than"

    view |> form("#service-form", service: %{name: "Colour", minutes: "90"}) |> render_submit()
    assert ["Colour", "Haircut"] = for(s <- Bookings.list_services(site.id), do: s.name)

    html =
      view |> form("#booking-settings", settings: %{hours: %{"1" => "late"}}) |> render_submit()

    assert html =~ "Monday"
    assert Bookings.settings(site)["hours"]["1"] == "09:00-12:00"

    view
    |> form("#booking-settings",
      settings: %{hours: %{"1" => ""}, days_off: "2027-12-25", notice_hours: "3"}
    )
    |> render_submit()

    assert %{"hours" => %{"1" => ""}, "days_off" => ["2027-12-25"], "notice_hours" => 3} =
             Bookings.settings(site)
  end

  # ---- an agent ----

  test "the tools", %{user: user, site: site, service: service} do
    run = fn tool, input -> Tools.call(site, user, tool, input) end

    assert {:ok, %{"open" => true, "services" => [_]}} = run.("get_bookings", %{})
    assert {:ok, %{"hours" => hours}} = run.("update_bookings", %{"hours" => %{"1" => ""}})
    assert %{"1" => "", "2" => "09:00-12:00"} = hours
    assert {:error, _} = run.("update_bookings", %{"timezone" => "Mars/Base"})
    assert {:ok, %{id: id}} = run.("create_service", %{"name" => "Beard", "minutes" => 20})
    assert {:ok, %{minutes: 25}} = run.("update_service", %{"service" => id, "minutes" => 25})
    assert {:ok, _} = run.("delete_service", %{"service" => id})
    assert {:error, _} = run.("delete_service", %{"service" => id})
    assert [%{id: only}] = Bookings.list_services(site.id)
    assert only == service.id
  end
end
