defmodule MastheadWeb.AdminLive.ShopSettings do
  @moduledoc "Opening a shop: where payments go, and how orders reach customers."
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, {:module_on, "ecommerce"}}

  import MastheadWeb.AdminLive.Components
  alias Masthead.{Content, Products, Shop}
  alias Masthead.Products.Product
  alias Phoenix.LiveView.JS

  @impl true
  def mount(_params, _session, socket) do
    site = socket.assigns.site
    # Also how an owner who comes back from Stripe sees that it worked.
    if connected?(socket), do: Shop.refresh_account(site)

    {:ok,
     socket
     |> assign(
       page_title: "Shop — #{site.name}",
       errors: %{},
       currency: Products.settings(site)["currency"],
       pages: Enum.map(Content.list_published_pages(site.id), &{&1.title, &1.slug})
     )
     |> reload()}
  end

  defp reload(socket) do
    settings = Shop.settings(socket.assigns.site)
    typed = Map.put(settings, "shipping_price", Product.decimal(settings["shipping_cents"]))

    assign(socket,
      settings: settings,
      typed: typed,
      missing: Shop.missing(settings),
      account: account(settings)
    )
  end

  # How the Stripe account stands, as `{pill class, label, explanation}`.
  defp account(%{"account_ready" => true}),
    do: {"pill-ok", "Connected", "You can receive payments."}

  defp account(%{"account_id" => nil}),
    do: {"pill-warn", "Not connected", "Connect Stripe to receive payments."}

  defp account(_started) do
    {"pill-warn", "Not finished",
     "Stripe needs more information before you can receive payments, or is still checking it."}
  end

  defp country_names([]), do: "None yet"
  defp country_names(codes) when length(codes) > 4, do: "#{length(codes)} countries"
  defp country_names(codes), do: Enum.map_join(codes, ", ", &Shop.country_name/1)

  @impl true
  def handle_event("connect", _params, socket) do
    site = socket.assigns.site

    case Shop.connect_url(site, url(~p"/#{site.slug}/shop")) do
      {:ok, url} -> {:noreply, redirect(socket, external: url)}
      {:error, reason} -> {:noreply, put_flash(socket, :error, "Stripe: #{reason}")}
    end
  end

  def handle_event("disconnect", _params, socket) do
    {:ok, _row} = Shop.disconnect(socket.assigns.site)

    {:noreply,
     socket |> reload() |> put_flash(:info, "Your shop is closed until you connect an account.")}
  end

  def handle_event("save", %{"shop" => params}, socket) do
    params =
      Map.merge(params, %{
        "pickup" => params["pickup"] == "true",
        "shipping" => params["shipping"] == "true",
        "countries" => Map.get(params, "countries", [])
      })

    case Shop.update_settings(socket.assigns.site, params) do
      {:ok, _row} ->
        {:noreply, socket |> assign(errors: %{}) |> reload() |> put_flash(:info, "Saved.")}

      {:error, errors} ->
        {:noreply, assign(socket, errors: errors, typed: Map.merge(socket.assigns.typed, params))}
    end
  end

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  attr :message, :string, default: nil
  defp error(assigns), do: ~H|<span :if={@message} class="error">{@message}</span>|

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title="Shop settings"
      lede="How customers pay you, and how they get what they bought."
      parents={[{"Orders", ~p"/#{@site.slug}/orders"}]}
      width={:narrow}
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:orders}
    >
      <div :if={@missing != []} class="module-notice" id="shop-missing">
        <strong>Before your shop opens:</strong>
        <ul>
          <li :for={step <- @missing}>{step}</li>
        </ul>
      </div>
      <p :if={@missing == []} class="module-notice module-notice-good" id="shop-open">
        Your shop is open. Products with a price can be ordered on your site.
      </p>

      <div class="form settings-form">
        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Payments</h2>
            <p>
              Customers pay you directly, on your own Stripe account. Masthead takes no part of it; Stripe charges its own fees.
            </p>
          </header>
          <div class="settings-fields">
            <div class="domain-summary">
              <div>
                <span class={["pill", elem(@account, 0)]}>{elem(@account, 1)}</span>
                <p class="muted">
                  {elem(@account, 2)}
                  <a
                    :if={@settings["account_ready"]}
                    href="https://dashboard.stripe.com"
                    target="_blank"
                    rel="noopener"
                  >
                    Open the Stripe dashboard
                  </a>
                </p>
              </div>
              <div class="row-actions">
                <button
                  :if={@settings["account_id"]}
                  type="button"
                  class="btn"
                  phx-click="disconnect"
                  data-confirm="Disconnect this Stripe account? Your shop closes until you connect one again. The account itself stays yours."
                >
                  Disconnect
                </button>
                <button
                  :if={not @settings["account_ready"]}
                  type="button"
                  class="btn btn-primary"
                  phx-click="connect"
                  phx-disable-with="One moment…"
                >
                  {if @settings["account_id"], do: "Continue with Stripe", else: "Connect Stripe"}
                </button>
              </div>
            </div>
          </div>
        </section>
      </div>

      <form id="shop-settings" phx-submit="save" class="form settings-form module-settings">
        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Delivery</h2>
            <p>How orders reach your customers. They choose one while ordering.</p>
          </header>
          <div class="settings-fields">
            <label class="check-line">
              <input type="checkbox" name="shop[pickup]" value="true" checked={@typed["pickup"]} />
              Customers can pick up their order
            </label>
            <label class="needs-pickup">
              Where and when to pick it up
              <input
                type="text"
                name="shop[pickup_info]"
                value={@typed["pickup_info"]}
                maxlength="500"
                placeholder="Main Street 1, Tuesday to Saturday from 9 to 5"
              />
            </label>
            <label class="check-line">
              <input type="checkbox" name="shop[shipping]" value="true" checked={@typed["shipping"]} />
              I ship orders
            </label>
            <label class="needs-shipping">
              Shipping costs per order in {@currency}
              <input
                type="text"
                inputmode="decimal"
                name="shop[shipping_price]"
                value={@typed["shipping_price"]}
              />
              <.error message={@errors["shipping_price"]} />
            </label>
            <details
              id="shop-countries"
              class="country-list needs-shipping"
              phx-mounted={JS.ignore_attributes(["open"])}
            >
              <summary>
                <span>Countries you ship to</span>
                <span class="muted">{country_names(@typed["countries"])}</span>
              </summary>
              <div>
                <label :for={code <- Shop.countries()} class="check-line">
                  <input
                    type="checkbox"
                    name="shop[countries][]"
                    value={code}
                    checked={code in @typed["countries"]}
                  />
                  {Shop.country_name(code)}
                </label>
              </div>
            </details>
            <.error message={@errors["countries"]} />
          </div>
        </section>

        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Customers</h2>
            <p>What customers need to know about you.</p>
          </header>
          <div class="settings-fields">
            <label>
              Your email address <input type="text" name="shop[email]" value={@typed["email"]} />
              <small>Customers see it, and their answers to order emails go there.</small>
              <.error message={@errors["email"]} />
            </label>
            <label>
              Terms and conditions
              <select name="shop[terms_page]">
                {Phoenix.HTML.Form.options_for_select([{"None", ""} | @pages], @typed["terms_page"])}
              </select>
              <small>
                A page of your site, linked in the cart. As the seller you decide on returns, and
                are the one responsible for VAT and consumer law.
              </small>
              <.error message={@errors["terms_page"]} />
            </label>
          </div>
        </section>

        <div class="save-bar">
          <button type="submit" class="btn btn-primary" data-shortcut="save">Save</button>
        </div>
      </form>
    </.shell>
    """
  end
end
