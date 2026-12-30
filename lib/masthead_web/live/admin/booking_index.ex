defmodule MastheadWeb.AdminLive.BookingIndex do
  @moduledoc "The agenda. Also there when the module is off: appointments stay the owner's."
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, :modules_enabled}

  import MastheadWeb.AdminLive.Components
  alias Masthead.{Bookings, Modules}

  @limit 200

  @impl true
  def mount(_params, _session, socket) do
    site = socket.assigns.site

    {:ok,
     assign(socket,
       page_title: "Bookings — #{site.name}",
       on?: Modules.on?(site, "bookings"),
       missing: Bookings.missing(site),
       limit: @limit
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    which = if params["show"] == "past", do: :past, else: :upcoming
    {:noreply, socket |> assign(which: which) |> reload()}
  end

  defp reload(socket) do
    bookings = Bookings.list(socket.assigns.site.id, socket.assigns.which, @limit)
    days = Enum.chunk_by(bookings, &NaiveDateTime.to_date(&1.local_start))
    assign(socket, bookings: bookings, days: days)
  end

  @impl true
  def handle_event("cancel", %{"id" => id}, socket) do
    %{site: site} = socket.assigns

    site
    |> Bookings.cancel(Bookings.get!(site.id, id), :owner)
    |> after_change(socket, "Cancelled, and the customer got an email.")
  end

  def handle_event("delete", %{"id" => id}, socket),
    do:
      socket.assigns.site.id
      |> Bookings.get!(id)
      |> Bookings.delete()
      |> after_change(socket, "Deleted.")

  defp after_change({:ok, _booking}, socket, message),
    do: {:noreply, socket |> reload() |> put_flash(:info, message)}

  defp after_change({:error, reason}, socket, _message),
    do: {:noreply, socket |> reload() |> put_flash(:error, reason)}

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  defp day([booking | _]), do: Calendar.strftime(booking.local_start, "%A %-d %B %Y")

  defp span(booking) do
    minutes = DateTime.diff(booking.ends_at, booking.starts_at, :minute)
    ending = NaiveDateTime.add(booking.local_start, minutes, :minute)
    "#{Calendar.strftime(booking.local_start, "%H:%M")} – #{Calendar.strftime(ending, "%H:%M")}"
  end

  defp mailto(email), do: "mailto:" <> URI.encode(email, &(&1 == ?@ or URI.char_unreserved?(&1)))

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title="Bookings"
      lede="Who comes when. You also get an email for each appointment."
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:bookings}
    >
      <:actions>
        <.link :if={@on?} navigate={~p"/#{@site.slug}/bookings/settings"} class="btn">
          Services and hours
        </.link>
      </:actions>

      <p :if={not @on?} class="module-notice">
        Bookings is off, so nobody can make an appointment.
        <.link navigate={~p"/#{@site.slug}/modules"}>Turn it on under Modules</.link>
      </p>
      <.theme_notice :if={@on?} site={@site} key="bookings" />
      <p :if={@on? and @missing != []} class="module-notice">
        Visitors can't book yet.
        <.link navigate={~p"/#{@site.slug}/bookings/settings"}>See what is left to do</.link>
      </p>

      <div class="admin-toolbar">
        <div class="admin-filters">
          <.link
            patch={~p"/#{@site.slug}/bookings"}
            class={["btn btn-sm", @which == :upcoming && "btn-primary"]}
          >
            To come
          </.link>
          <.link
            patch={~p"/#{@site.slug}/bookings?show=past"}
            class={["btn btn-sm", @which == :past && "btn-primary"]}
          >
            Past and cancelled
          </.link>
        </div>
        <div :if={length(@bookings) == @limit} class="admin-toolbar-hint">
          <span>Showing {@limit} appointments.</span>
        </div>
      </div>

      <section :for={bookings <- @days} class="agenda-day">
        <h2 class="section-heading">{day(bookings)}</h2>
        <.rows>
          <.row
            :for={booking <- bookings}
            id={"booking-#{booking.id}"}
            title={booking.name}
            class="agenda-row"
          >
            <:media><span class="agenda-time">{span(booking)}</span></:media>
            <span>{booking.service_name}</span>
            <a href={mailto(booking.email)}>{booking.email}</a>
            <span :if={booking.phone != ""}>{booking.phone}</span>
            <p :if={booking.note != ""} class="agenda-note" phx-no-format>{booking.note}</p>
            <:meta :if={booking.status == "canceled"}>
              <span class="pill pill-danger">Cancelled</span>
            </:meta>
            <:menu>
              <button
                :if={Bookings.upcoming?(booking)}
                type="button"
                class="is-danger"
                phx-click="cancel"
                phx-value-id={booking.id}
                data-confirm={"Cancel the appointment with #{booking.name}? They get an email."}
              >
                Cancel appointment
              </button>
              <button
                :if={not Bookings.upcoming?(booking)}
                type="button"
                class="is-danger"
                phx-click="delete"
                phx-value-id={booking.id}
                data-confirm="Delete this appointment and the customer's details?"
              >
                Delete
              </button>
            </:menu>
          </.row>
        </.rows>
      </section>

      <div :if={@bookings == []} class="empty-state">
        <h2>{if @which == :past, do: "Nothing here yet", else: "No appointments yet"}</h2>
        <p :if={@which == :upcoming}>
          Visitors book at /book on your site.
        </p>
      </div>
    </.shell>
    """
  end
end
