defmodule MastheadWeb.AdminLive.BookingSettings do
  @moduledoc "What can be booked, and when."
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, {:module_on, "bookings"}}

  import MastheadWeb.AdminLive.Components
  alias Masthead.Bookings
  alias Masthead.Bookings.Service

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Bookings — #{socket.assigns.site.name}",
       errors: %{},
       timezones: Bookings.timezones(),
       typed: Bookings.settings(socket.assigns.site)
     )
     |> edit(nil)
     |> reload()}
  end

  defp reload(socket) do
    site = socket.assigns.site
    assign(socket, services: Bookings.list_services(site.id), missing: Bookings.missing(site))
  end

  defp edit(socket, service),
    do:
      assign(socket,
        editing: service,
        form: service && to_form(Bookings.change_service(service), as: :service)
      )

  # ---- services ----

  @impl true
  def handle_event("new", _params, socket), do: {:noreply, edit(socket, %Service{})}
  def handle_event("close", _params, socket), do: {:noreply, edit(socket, nil)}

  def handle_event("edit", %{"id" => id}, socket),
    do: {:noreply, edit(socket, Bookings.get_service(socket.assigns.site.id, id))}

  def handle_event("save_service", %{"service" => params}, socket) do
    case save(socket.assigns.site, socket.assigns.editing, params) do
      {:ok, service} ->
        {:noreply,
         socket |> edit(nil) |> reload() |> put_flash(:info, "#{service.name} is saved.")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, as: :service))}
    end
  end

  # A second click finds nothing.
  def handle_event("delete", %{"id" => id}, socket) do
    service = Bookings.get_service(socket.assigns.site.id, id)
    if service, do: Bookings.delete_service(service)
    {:noreply, socket |> edit(nil) |> reload() |> put_flash(:info, "Deleted.")}
  end

  # ---- hours ----

  def handle_event("save_settings", %{"settings" => params}, socket) do
    params =
      Map.merge(params, %{
        "show_in_nav" => params["show_in_nav"] == "true",
        "notice_hours" => number(params["notice_hours"]),
        "days_ahead" => number(params["days_ahead"]),
        "days_off" => String.split(params["days_off"] || "", ~r/[\s,]+/, trim: true)
      })

    case Bookings.update_settings(socket.assigns.site, params) do
      {:ok, _row} ->
        settings = Bookings.settings(socket.assigns.site)

        {:noreply,
         socket |> assign(errors: %{}, typed: settings) |> reload() |> put_flash(:info, "Saved.")}

      {:error, errors} ->
        typed = Map.merge(socket.assigns.typed, params)
        {:noreply, assign(socket, errors: errors, typed: typed)}
    end
  end

  defp save(site, %Service{id: nil}, params), do: Bookings.create_service(site, params)
  defp save(_site, service, params), do: Bookings.update_service(service, params)

  # What isn't a number stays as it was typed, for the message about it.
  defp number(text) do
    case Integer.parse(text || "") do
      {number, ""} -> number
      _ -> text
    end
  end

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  attr :message, :string, default: nil
  defp error(assigns), do: ~H|<span :if={@message} class="error">{@message}</span>|

  defp message(field), do: Enum.map_join(field.errors, ", ", &translate/1) |> blank_to_nil()

  defp translate({message, opts}),
    do: String.replace(message, "%{number}", to_string(opts[:number]))

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(text), do: text

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title="Services and hours"
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:bookings}
    >
      <:actions>
        <.link navigate={~p"/#{@site.slug}/bookings"} class="btn">All appointments</.link>
      </:actions>

      <div :if={@missing != []} class="module-notice" id="bookings-missing">
        <strong>Before visitors can book:</strong>
        <ul>
          <li :for={step <- @missing}>{step}</li>
        </ul>
      </div>
      <p :if={@missing == []} class="module-notice module-notice-good" id="bookings-open">
        Visitors can book at /book. Put <code>[booking]</code> on any page to show it there too.
      </p>

      <div class="form settings-form">
        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Services</h2>
            <p>What can be booked. There is one agenda, so appointments never overlap.</p>
          </header>
          <div class="settings-fields">
            <ul :if={@services != []} class="manage-list">
              <li :for={service <- @services} class="manage-row" id={"service-#{service.id}"}>
                <span class="service-name">
                  <strong>{service.name}</strong> <span class="muted">{service.minutes} minutes</span>
                </span>
                <span class="row-actions">
                  <button type="button" class="btn btn-sm" phx-click="edit" phx-value-id={service.id}>
                    Edit
                  </button>
                  <button
                    type="button"
                    class="btn btn-danger btn-sm"
                    phx-click="delete"
                    phx-value-id={service.id}
                    data-confirm={"Delete #{service.name}? Appointments that were made stay."}
                  >
                    Delete
                  </button>
                </span>
              </li>
            </ul>
            <form :if={@editing} id="service-form" phx-submit="save_service" class="service-form">
              <label>
                Name
                <input
                  type="text"
                  name="service[name]"
                  value={@form[:name].value}
                  maxlength="100"
                  placeholder="First consultation"
                />
                <.error message={message(@form[:name])} />
              </label>
              <label>
                How many minutes it takes
                <input type="number" name="service[minutes]" value={@form[:minutes].value} min="5" />
                <.error message={message(@form[:minutes])} />
              </label>
              <label>
                In short
                <input
                  type="text"
                  name="service[description]"
                  value={@form[:description].value}
                  maxlength="500"
                />
              </label>
              <div class="row-actions">
                <button type="submit" class="btn btn-primary btn-sm">Save service</button>
                <button type="button" class="btn btn-sm" phx-click="close">Cancel</button>
              </div>
            </form>
            <div :if={@editing == nil}>
              <button type="button" class="btn" phx-click="new">+ New service</button>
            </div>
          </div>
        </section>
      </div>

      <form
        id="booking-settings"
        phx-submit="save_settings"
        class="form settings-form module-settings"
      >
        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Hours</h2>
            <p>
              Such as 9:00-12:00, 13:00-17:00. Leave a day empty when you are closed.
            </p>
          </header>
          <div class="settings-fields">
            <label :for={day <- Bookings.days()} class="hours-row">
              <span>{Bookings.day_name(day)}</span>
              <input
                type="text"
                name={"settings[hours][#{day}]"}
                value={@typed["hours"][day]}
                placeholder="Closed"
              />
            </label>
            <.error message={@errors["hours"]} />
            <label>
              Time zone
              <select name="settings[timezone]">
                {Phoenix.HTML.Form.options_for_select(@timezones, @typed["timezone"])}
              </select>
            </label>
            <label>
              Days off
              <input
                type="text"
                name="settings[days_off]"
                value={Enum.join(@typed["days_off"], ", ")}
                placeholder="2027-12-25, 2027-12-26"
              />
              <small>Year, month, day. Appointments that were made already stay.</small>
              <.error message={@errors["days_off"]} />
            </label>
            <label>
              Hours beforehand
              <input
                type="number"
                name="settings[notice_hours]"
                value={@typed["notice_hours"]}
                min="0"
              />
              <small>How late someone can still book.</small>
              <.error message={@errors["notice_hours"]} />
            </label>
            <label>
              Days ahead
              <input type="number" name="settings[days_ahead]" value={@typed["days_ahead"]} min="1" />
              <small>How far ahead someone can book.</small>
              <.error message={@errors["days_ahead"]} />
            </label>
          </div>
        </section>
        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Your site</h2>
            <p>How visitors find it, and reach you.</p>
          </header>
          <div class="settings-fields">
            <label>
              Title
              <input type="text" name="settings[title]" value={@typed["title"]} maxlength="60" />
            </label>
            <label class="check-line">
              <input
                type="checkbox"
                name="settings[show_in_nav]"
                value="true"
                checked={@typed["show_in_nav"]}
              /> Show in the site's menu
            </label>
            <label>
              Your email address <input type="text" name="settings[email]" value={@typed["email"]} />
              <small>Customers see it, and their answers to emails go there.</small>
              <.error message={@errors["email"]} />
            </label>
            <div>
              <button type="submit" class="btn btn-primary" data-shortcut="save">Save</button>
            </div>
          </div>
        </section>
      </form>
    </.shell>
    """
  end
end
