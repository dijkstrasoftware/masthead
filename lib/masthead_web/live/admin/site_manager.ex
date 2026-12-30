defmodule MastheadWeb.AdminLive.SiteManager do
  @moduledoc """
  What a platform admin can give one site, in a modal per `view`: `:gifts` for Pro
  and modules, `:storage` for its storage limit.

  It stays open after a change and says there how it went, so several things can be
  set in one go. The page around it hears `{:site_managed, site}` after each, and
  closes it on the `"close_manage_modal"` event.
  """
  use MastheadWeb, :live_component

  import MastheadWeb.AdminLive.Components, only: [storage_meter: 1, format_bytes: 1]
  alias Masthead.{Licenses, Modules, Sites, Uploads}
  alias MastheadWeb.AdminLive.ModuleNav

  @megabyte 1024 * 1024
  @max_months 120
  @durations [
    {"1 month", 1},
    {"3 months", 3},
    {"6 months", 6},
    {"1 year", 12},
    {"2 years", 24}
  ]

  @impl true
  def mount(socket), do: {:ok, assign(socket, notice: nil, durations: @durations)}

  @impl true
  def update(assigns, socket), do: {:ok, socket |> assign(assigns) |> load(assigns.site)}

  defp load(socket, site) do
    assign(socket,
      site: site,
      modules: modules(site),
      storage_used: Uploads.storage_used(site.id)
    )
  end

  defp modules(site),
    do: for(module <- Modules.giftable(), do: {module, Modules.fetch(site, module.key)})

  # ---- events ----

  @impl true
  def handle_event("gift_pro", %{"months" => months}, socket) do
    with_months(months, socket, &gift_pro(socket.assigns.site, &1))
  end

  def handle_event("gift_module", %{"module" => key, "months" => months}, socket) do
    with_months(months, socket, &gift_module(socket.assigns.site, key, &1))
  end

  def handle_event("set_storage_limit", %{"mb" => mb}, socket) do
    case parse_megabytes(mb) do
      {:ok, bytes} -> report(socket, set_storage(socket.assigns.site, bytes))
      :error -> report(socket, {:error, "Enter a whole number of MB above 0, or leave it empty."})
    end
  end

  defp with_months(text, socket, gift) do
    case Integer.parse(text) do
      {months, ""} when months in 1..@max_months ->
        report(socket, gift.(months))

      _ ->
        report(socket, {:error, "Enter a whole number of months between 1 and #{@max_months}."})
    end
  end

  defp report(socket, {kind, message}) do
    site = Sites.get_site!(socket.assigns.site.id)
    send(self(), {:site_managed, site})
    {:noreply, socket |> load(site) |> assign(notice: {kind, message})}
  end

  defp gift_pro(site, months) do
    {:ok, site} = Licenses.gift(site, months)
    {:info, "Pro is on until #{on_date(site.license_expires_at)}."}
  end

  defp gift_module(site, key, months) do
    case Enum.find(Modules.giftable(), &(&1.key == key)) do
      nil -> {:error, "This module can't be gifted."}
      module -> gift_known_module(site, module, months)
    end
  end

  defp gift_known_module(site, module, months) do
    case Modules.gift(site, module.key, months) do
      {:ok, row} -> {:info, "#{module.name} is on until #{on_date(row.expires_at)}."}
      {:error, :subscribed} -> {:error, "This site pays for #{module.name} already."}
      {:error, reason} -> {:error, reason}
    end
  end

  defp set_storage(site, bytes) do
    {:ok, site} = Sites.set_storage_limit(site, bytes)
    {:info, "This site can now store #{format_bytes(Uploads.storage_limit(site))}."}
  end

  defp parse_megabytes(""), do: {:ok, nil}

  defp parse_megabytes(mb) do
    case Integer.parse(mb) do
      {value, ""} when value > 0 -> {:ok, value * @megabyte}
      _ -> :error
    end
  end

  # ---- what it says ----

  defp title(:gifts), do: if(Modules.enabled?(), do: "Pro and modules", else: "Gift Pro")
  defp title(:storage), do: "Storage limit"

  defp limit_megabytes(site),
    do: site.storage_limit_bytes && div(site.storage_limit_bytes, @megabyte)

  defp on_date(at), do: Calendar.strftime(at, "%-d %B %Y")

  defp license_note(site) do
    if Licenses.paid?(site),
      do: "On until #{on_date(site.license_expires_at)}",
      else: "Not on Pro"
  end

  defp module_note(row) do
    cond do
      Modules.subscribed?(row) and Modules.active?(row) ->
        "Paid by the site until #{on_date(row.expires_at)}"

      Modules.subscribed?(row) ->
        "Off, a payment failed"

      Modules.active?(row) ->
        "On until #{on_date(row.expires_at)}"

      true ->
        "Off"
    end
  end

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :icon, :string, required: true
  attr :note, :string, required: true
  attr :on?, :boolean, required: true
  attr :event, :string, required: true
  attr :module, :string, default: nil
  attr :giftable?, :boolean, default: true
  attr :durations, :list, required: true
  attr :target, :any, required: true

  defp gift_row(assigns) do
    ~H"""
    <form id={@id} class="manage-row" phx-submit={@event} phx-target={@target}>
      <span class={["manage-icon", @on? && "is-on"]}><.icon name={@icon} class="size-5" /></span>
      <div class="manage-text">
        <strong>{@name}</strong>
        <span class={@on? && "is-on"}>{@note}</span>
      </div>
      <input :if={@module} type="hidden" name="module" value={@module} />
      <div :if={@giftable?} class="manage-controls">
        <select name="months" id={@id <> "-months"} aria-label={"How long to gift #{@name}"}>
          {Phoenix.HTML.Form.options_for_select(@durations, 3)}
        </select>
        <button type="submit" class="btn">Gift</button>
      </div>
    </form>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div
      id={@id}
      class="dialog-backdrop"
      phx-window-keydown="close_manage_modal"
      phx-key="Escape"
    >
      <button
        type="button"
        phx-click="close_manage_modal"
        class="dialog-close-overlay"
        aria-label="Close"
        tabindex="-1"
      >
      </button>
      <div class="dialog" role="dialog" aria-modal="true" aria-labelledby={@id <> "-title"}>
        <header class="dialog-header">
          <h2 id={@id <> "-title"}>{title(@view)} — {@site.name}</h2>
          <button type="button" phx-click="close_manage_modal" class="dialog-close" aria-label="Close">
            &times;
          </button>
        </header>

        <div class="manage-body">
          <section :if={@view == :gifts}>
            <div class="manage-list">
              <.gift_row
                id="gift-pro"
                name="Pro"
                icon="hero-sparkles"
                note={license_note(@site)}
                on?={Licenses.paid?(@site)}
                event="gift_pro"
                durations={@durations}
                target={@myself}
              />
              <.gift_row
                :for={{module, row} <- @modules}
                id={"gift-" <> module.key}
                name={module.name}
                icon={ModuleNav.icon_name(module.key)}
                note={module_note(row)}
                on?={Modules.active?(row)}
                event="gift_module"
                module={module.key}
                giftable?={not Modules.subscribed?(row)}
                durations={@durations}
                target={@myself}
              />
            </div>
            <p class="manage-hint">Gifts are free for the site and add to the time it has left.</p>
          </section>

          <section :if={@view == :storage} class="manage-list">
            <div class="manage-row manage-storage">
              <.storage_meter used={@storage_used} limit={Uploads.storage_limit(@site)} />
            </div>
            <form
              id="storage-limit"
              class="manage-row"
              phx-submit="set_storage_limit"
              phx-target={@myself}
            >
              <div class="manage-text">
                <strong>Limit</strong>
                <span>Leave empty for 1 GB</span>
              </div>
              <div class="manage-controls">
                <label class="manage-unit">
                  <input
                    type="number"
                    name="mb"
                    value={limit_megabytes(@site)}
                    placeholder="1024"
                    min="1"
                    step="1"
                    autocomplete="off"
                    aria-label="Storage limit in MB"
                  />
                  <span aria-hidden="true">MB</span>
                </label>
                <button type="submit" class="btn">Save</button>
              </div>
            </form>
          </section>
        </div>

        <footer class="manage-footer">
          <p role="status" class={@notice && "is-#{elem(@notice, 0)}"}>
            {@notice && elem(@notice, 1)}
          </p>
          <button type="button" phx-click="close_manage_modal" class="btn btn-primary">Done</button>
        </footer>
      </div>
    </div>
    """
  end
end
