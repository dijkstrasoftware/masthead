defmodule MastheadWeb.AdminLive.SiteModules do
  @moduledoc "The catalogue of modules for one site: what it has, and adding or cancelling."
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, :modules_enabled}

  import MastheadWeb.AdminLive.Components
  alias Masthead.{Billing, Licenses, Modules, Realtime, Sites, Themes}
  alias Masthead.Themes.Support
  alias MastheadWeb.AdminLive.ModuleNav

  @impl true
  def mount(_params, _session, socket) do
    site = socket.assigns.site
    if connected?(socket), do: Realtime.subscribe(Realtime.settings_topic(site.id))

    {:ok, socket |> assign(page_title: "Modules — #{site.name}", buying: nil) |> reload()}
  end

  @impl true
  def handle_params(%{"checkout" => "success"}, _uri, socket) do
    {:noreply,
     socket
     |> put_flash(:info, "Thank you! If it isn't on yet, it will be in a moment.")
     |> push_patch(to: ~p"/#{socket.assigns.site.slug}/modules", replace: true)}
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  # The payment came through, possibly in another window.
  @impl true
  def handle_info({:realtime, :settings}, socket) do
    ModuleNav.reload()
    {:noreply, socket |> assign(site: Sites.get_site!(socket.assigns.site.id)) |> reload()}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  defp reload(socket) do
    site = socket.assigns.site

    assign(socket,
      rows: Map.new(Modules.list(site), &{&1.module, &1}),
      current_plan: Billing.current_plan(site),
      theme: Themes.get_theme(site.theme_id)
    )
  end

  @impl true
  def handle_event("add", %{"module" => key}, socket) do
    if Modules.free?(key),
      do: socket.assigns.site |> Modules.add_free(key) |> open_module(socket),
      else: {:noreply, assign(socket, buying: Modules.for_sale?(key) && Modules.get(key))}
  end

  def handle_event("close", _params, socket), do: {:noreply, assign(socket, buying: nil)}

  def handle_event("buy", %{"module" => key, "plan" => plan}, socket) do
    site = socket.assigns.site

    case Billing.buy(site, key, plan, url(~p"/#{site.slug}/modules")) do
      {:ok, url} -> {:noreply, redirect(socket, external: url)}
      {:error, reason} -> {:noreply, socket |> assign(buying: nil) |> put_flash(:error, reason)}
    end
  end

  def handle_event("keep", %{"module" => key}, socket) do
    plan = socket.assigns.rows[key].plan
    handle_event("buy", %{"module" => key, "plan" => plan}, socket)
  end

  def handle_event("remove", %{"module" => key}, socket) do
    site = socket.assigns.site

    result =
      if Modules.free?(key), do: Modules.remove_free(site, key), else: Billing.cancel(site, key)

    after_removal(result, key, socket)
  end

  defp open_module({:ok, row}, socket),
    do:
      {:noreply, push_navigate(socket, to: ModuleNav.page_path(socket.assigns.site, row.module))}

  defp open_module({:error, reason}, socket), do: {:noreply, put_flash(socket, :error, reason)}

  # A free module is gone from the sidebar at once, so the page loads anew.
  defp after_removal({:ok, _}, key, socket) do
    {:noreply,
     socket
     |> put_flash(:info, removed(key))
     |> push_navigate(to: ~p"/#{socket.assigns.site.slug}/modules")}
  end

  defp after_removal({:error, reason}, _key, socket),
    do: {:noreply, put_flash(socket, :error, reason)}

  defp removed(key) do
    name = Modules.get(key).name

    if Modules.free?(key),
      do: "#{name} is off. Its data is kept.",
      else: "#{name} is cancelled. You can use it until the paid period ends."
  end

  # ---- what a card says ----

  defp state(module, row) do
    cond do
      Modules.active?(row) and row.status == "canceling" -> :canceling
      Modules.active?(row) -> :on
      match?(%{status: "past_due"}, row) -> :past_due
      module.available -> :off
      true -> :soon
    end
  end

  defp pill(state) when state in [:on, :included], do: {"pill-ok", "On"}
  defp pill(:canceling), do: {"pill-warn", "Cancelled"}
  defp pill(:past_due), do: {"pill-danger", "Payment failed"}
  defp pill(:soon), do: {"pill-draft", "Coming soon"}
  defp pill(:off), do: nil

  defp price(%{monthly: nil}), do: "Free"
  defp price(module), do: Licenses.format(Modules.amount(module.key, "monthly")) <> " a month"

  defp detail(:on, %{plan: "gift"} = row), do: "Free until #{on_date(row.expires_at)}"
  defp detail(:on, %{expires_at: %DateTime{} = at}), do: "Renews on #{on_date(at)}"
  defp detail(:canceling, row), do: "Works until #{on_date(row.expires_at)}"

  defp detail(:past_due, _row),
    do: "Off until the card is updated: Settings, Manage billing. Your data is safe."

  defp detail(:off, %{status: "canceled"}), do: "Everything you made is still there."
  defp detail(_state, _row), do: nil

  defp on_date(at), do: Calendar.strftime(at, "%-d %B %Y")

  # Whether the module could be shown at all with the theme the site has.
  defp fits?(theme, module),
    do: Support.supports?(theme, [module.key | Modules.included(module.key)])

  defp plans(module, current) do
    for {name, plan} <- Licenses.plans(), current in [nil, name] do
      %{name: name, label: plan.label, amount: Modules.amount(module.key, name)}
    end
  end

  defp paid_parts(module, rows) do
    for key <- Modules.included(module.key),
        Modules.subscribed?(rows[key]),
        do: Modules.get(key).name
  end

  defp remove_question(module) do
    if Modules.free?(module.key),
      do: "Turn off #{module.name}? It disappears from your site. Everything you made is kept.",
      else:
        "Cancel #{module.name}? It keeps working until the paid period ends, and your data is kept."
  end

  attr :module, :map, required: true
  attr :whole, :string, default: nil, doc: "the module that this one is already part of"
  attr :row, :map, default: nil
  attr :site, :map, required: true
  attr :theme, :map, required: true

  defp module_card(assigns) do
    state = if assigns.whole, do: :included, else: state(assigns.module, assigns.row)

    assigns =
      assign(assigns,
        state: state,
        pill: pill(state),
        detail: detail(state, assigns.row),
        fits?: state == :soon or fits?(assigns.theme, assigns.module)
      )

    ~H"""
    <article
      class={["module-card", tint_class(ModuleNav.area(@module.key))]}
      id={"module-#{@module.key}"}
    >
      <div class="module-card-head">
        <span class="format-icon">
          <.icon name={ModuleNav.icon_name(@module.key)} class="module-icon" />
        </span>
        <span :if={@pill} class={["pill", elem(@pill, 0)]}>{elem(@pill, 1)}</span>
      </div>
      <h2>{@module.name}</h2>
      <p class="module-price">{price(@module)}</p>
      <p>{@module.description}</p>
      <p :if={@whole} class="muted">Included in {Modules.get(@whole).name}</p>
      <p :if={@detail} class="muted">{@detail}</p>
      <p :if={not @fits?} class="module-theme">
        Your theme, {@theme.name}, doesn't support this.
        <.link navigate={~p"/#{@site.slug}/theme?#{[module: @module.key]}"}>
          Choose one that does
        </.link>
      </p>
      <div class="module-card-actions">
        <.link
          :if={@state in [:on, :canceling, :included]}
          navigate={ModuleNav.page_path(@site, @module.key)}
          class="btn btn-primary btn-sm"
        >
          Open
        </.link>
        <button
          :if={@state == :off}
          type="button"
          disabled={not @fits?}
          class="btn btn-primary btn-sm"
          phx-click="add"
          phx-value-module={@module.key}
        >
          Add {@module.name}
        </button>
        <button
          :if={@state == :canceling}
          type="button"
          class="btn btn-sm"
          phx-click="keep"
          phx-value-module={@module.key}
          phx-disable-with="One moment…"
        >
          Keep it
        </button>
        <button
          :if={
            @state in [:on, :past_due] and (@row.subscription_id != nil or Modules.free?(@module.key))
          }
          type="button"
          class="btn btn-sm"
          phx-click="remove"
          phx-value-module={@module.key}
          phx-disable-with="One moment…"
          data-confirm={remove_question(@module)}
        >
          {if Modules.free?(@module.key), do: "Turn off", else: "Cancel"}
        </button>
        <.link
          :if={@module.key == "forms" and @state == :off and @row != nil}
          navigate={~p"/#{@site.slug}/forms"}
          class="btn btn-sm"
        >
          See messages
        </.link>
        <.link
          :if={@module.key == "ecommerce" and @state in [:off, :past_due, :soon] and @row != nil}
          navigate={~p"/#{@site.slug}/orders"}
          class="btn btn-sm"
        >
          See orders
        </.link>
        <.link
          :if={@module.key == "bookings" and @state in [:off, :past_due, :soon] and @row != nil}
          navigate={~p"/#{@site.slug}/bookings"}
          class="btn btn-sm"
        >
          See appointments
        </.link>
      </div>
    </article>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title="Modules"
      lede="Add what this site needs. You can cancel at any time, and what you made is kept."
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:modules}
    >
      <div class="module-grid">
        <.module_card
          :for={module <- Modules.catalogue()}
          module={module}
          whole={Modules.included_in(@site, module.key)}
          row={@rows[module.key]}
          site={@site}
          theme={@theme}
        />
      </div>

      <div :if={@buying} class="dialog-backdrop" phx-window-keydown="close" phx-key="Escape">
        <button
          type="button"
          phx-click="close"
          class="dialog-close-overlay"
          aria-label="Close"
          tabindex="-1"
        >
        </button>
        <div class="dialog" id="buy-module">
          <header class="dialog-header">
            <h2>Add {@buying.name} to {@site.name}</h2>
            <button type="button" phx-click="close" class="dialog-close" aria-label="Close">
              &times;
            </button>
          </header>
          <div class="upgrade-body">
            <p class="upgrade-lede">
              {@buying.description}
              <span :if={@current_plan}>
                It joins this site's {@current_plan} subscription. You now pay only for the rest of
                the current period, from the card we already have. Choosing the price below buys it.
                <span :for={part <- paid_parts(@buying, @rows)}>
                  {part} is part of it, so you stop paying for that apart and get the rest of its
                  period back as a discount.
                </span>
              </span>
            </p>
            <div class={["plan-grid", @current_plan && "plan-grid-single"]}>
              <button
                :for={plan <- plans(@buying, @current_plan)}
                type="button"
                class="plan-card"
                phx-click="buy"
                phx-value-module={@buying.key}
                phx-value-plan={plan.name}
                phx-disable-with="One moment…"
              >
                <span class="plan-head"><span class="plan-name">{plan.name}</span></span>
                <span class="plan-price">
                  {Licenses.format(plan.amount)}<span class="plan-per">/{plan.label}</span>
                </span>
                <span class="plan-note">Billed every {plan.label}. Cancel any time.</span>
              </button>
            </div>
            <footer class="dialog-footer">
              <button type="button" phx-click="close" class="btn">Not now</button>
            </footer>
          </div>
        </div>
      </div>
    </.shell>
    """
  end
end
