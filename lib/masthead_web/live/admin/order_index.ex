defmodule MastheadWeb.AdminLive.OrderIndex do
  @moduledoc "What customers bought. Also there when the module is off: orders stay the owner's."
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, :modules_enabled}

  import MastheadWeb.AdminLive.Components
  alias Masthead.{Modules, Orders, Products, Shop}

  @limit 200

  @impl true
  def mount(_params, _session, socket) do
    site = socket.assigns.site

    {:ok,
     assign(socket,
       page_title: "Orders — #{site.name}",
       on?: Modules.on?(site, "ecommerce"),
       missing: Shop.missing(Shop.settings(site)),
       limit: @limit
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    which = if params["show"] == "all", do: :all, else: :open
    site_id = socket.assigns.site.id

    {:noreply,
     assign(socket,
       which: which,
       orders: Orders.list(site_id, which, @limit),
       open_count: Orders.count(site_id, :open),
       all_count: Orders.count(site_id, :all)
     )}
  end

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  @doc "An order's status as `{pill class, label}`."
  def status(%{status: "paid"}), do: {"pill-warn", "To do"}
  def status(%{status: "fulfilled", delivery: "pickup"}), do: {"pill-ok", "Ready"}
  def status(%{status: "fulfilled"}), do: {"pill-ok", "Sent"}
  def status(%{status: "refunded"}), do: {"pill-danger", "Refunded"}

  defp items(order), do: Enum.map_join(order.items, ", ", &"#{&1["quantity"]} × #{&1["name"]}")
  defp delivery(%{delivery: "pickup"}), do: "Pickup"
  defp delivery(_order), do: "Shipping"

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title="Orders"
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:orders}
    >
      <:actions>
        <.link :if={@on?} navigate={~p"/#{@site.slug}/shop"} class="btn">Shop settings</.link>
      </:actions>

      <p :if={not @on?} class="module-notice">
        Ecommerce is off, so nobody can order.
        <.link navigate={~p"/#{@site.slug}/modules"}>Turn it on under Modules</.link>
      </p>
      <p :if={@on? and @missing != []} class="module-notice">
        Your shop isn't open yet.
        <.link navigate={~p"/#{@site.slug}/shop"}>See what is left to do</.link>
      </p>

      <div :if={@all_count > 0} class="admin-toolbar">
        <div class="admin-filters">
          <.link
            patch={~p"/#{@site.slug}/orders"}
            class={["btn btn-sm", @which == :open && "btn-primary"]}
          >
            To do ({@open_count})
          </.link>
          <.link
            patch={~p"/#{@site.slug}/orders?show=all"}
            class={["btn btn-sm", @which == :all && "btn-primary"]}
          >
            All ({@all_count})
          </.link>
        </div>
        <div :if={length(@orders) == @limit} class="admin-toolbar-hint">
          <span>Showing the latest {@limit}.</span>
        </div>
      </div>

      <table :if={@orders != []} class="table table-cards">
        <thead>
          <tr>
            <th>Order</th>
            <th>Items</th>
            <th>Delivery</th>
            <th>Total</th>
            <th>Status</th>
          </tr>
        </thead>
        <tbody>
          <tr
            :for={order <- @orders}
            id={"order-#{order.id}"}
            class="row-link"
            phx-click={JS.navigate(~p"/#{@site.slug}/orders/#{order.id}")}
          >
            <td>
              <.link navigate={~p"/#{@site.slug}/orders/#{order.id}"} class="row-title">
                {order.number}, {order.name || order.email}
              </.link>
              <div class="muted">{Calendar.strftime(order.paid_at, "%-d %b %Y, %H:%M UTC")}</div>
            </td>
            <td data-label="Items"><span class="message-short">{items(order)}</span></td>
            <td data-label="Delivery">{delivery(order)}</td>
            <td data-label="Total">{Products.format_price(order.total_cents, order.currency)}</td>
            <td data-label="Status">
              <span class={["pill", elem(status(order), 0)]}>{elem(status(order), 1)}</span>
            </td>
          </tr>
        </tbody>
      </table>

      <div :if={@orders == [] and @all_count > 0} class="empty-state">
        <h2>All done</h2>
        <p>There are no orders waiting for you.</p>
      </div>
      <div :if={@all_count == 0} class="empty-state">
        <h2>No orders yet</h2>
        <p>Orders arrive here, and by email, as soon as they are paid.</p>
      </div>
    </.shell>
    """
  end
end
