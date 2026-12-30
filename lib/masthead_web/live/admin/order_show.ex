defmodule MastheadWeb.AdminLive.OrderShow do
  @moduledoc "One order: what to send to whom, and refunding it."
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, :modules_enabled}

  import MastheadWeb.AdminLive.Components
  alias Masthead.Accounts.UserNotifier
  alias Masthead.{Orders, Products}
  alias MastheadWeb.AdminLive.OrderIndex

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    order = Orders.get!(socket.assigns.site.id, id)
    {:ok, assign(socket, page_title: "Order #{order.number}", order: order)}
  end

  @impl true
  def handle_event("fulfill", _params, socket) do
    order = Orders.fulfill(socket.assigns.order)
    {:noreply, socket |> assign(order: order) |> put_flash(:info, told(order))}
  end

  def handle_event("refund", _params, socket) do
    case Orders.refund(socket.assigns.order) do
      {:ok, order} ->
        {:noreply, socket |> assign(order: order) |> put_flash(:info, "The order is refunded.")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, reason)}
    end
  end

  def handle_event("delete", _params, socket) do
    case Orders.delete(socket.assigns.order) do
      {:ok, order} -> {:noreply, leave(socket, order)}
      {:error, reason} -> {:noreply, put_flash(socket, :error, reason)}
    end
  end

  defp leave(socket, order) do
    socket
    |> put_flash(:info, "Order #{order.number} is deleted.")
    |> push_navigate(to: ~p"/#{socket.assigns.site.slug}/orders?show=all")
  end

  defp told(%{email: nil}), do: "Saved."
  defp told(order), do: "Saved, and #{order.email} got an email."

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  defp money(cents, order), do: Products.format_price(cents, order.currency)

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title={"Order #{@order.number}"}
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:orders}
    >
      <:actions>
        <.link navigate={~p"/#{@site.slug}/orders"} class="btn">All orders</.link>
      </:actions>

      <article class="message-detail">
        <header>
          <p>
            <span class={["pill", elem(OrderIndex.status(@order), 0)]}>
              {elem(OrderIndex.status(@order), 1)}
            </span>
            <span class="muted">
              Paid {Calendar.strftime(@order.paid_at, "%-d %B %Y, %H:%M UTC")}
            </span>
          </p>
          <div class="row-actions">
            <button
              :if={@order.status == "paid"}
              type="button"
              class="btn btn-primary btn-sm"
              phx-click="fulfill"
              phx-disable-with="One moment…"
            >
              {if @order.delivery == "pickup", do: "Ready to pick up", else: "Mark as sent"}
            </button>
            <button
              :if={@order.status in ~w(paid fulfilled)}
              type="button"
              class="btn btn-sm"
              phx-click="refund"
              phx-disable-with="One moment…"
              data-confirm={"Pay #{money(@order.total_cents - @order.refunded_cents, @order)} back to the customer? This can't be undone."}
            >
              Refund
            </button>
            <button
              :if={@order.status in ~w(fulfilled refunded)}
              type="button"
              class="btn btn-danger btn-sm"
              phx-click="delete"
              data-confirm="Delete this order and the customer's details? You may need it for your books. This can't be undone."
            >
              Delete
            </button>
          </div>
        </header>
        <dl>
          <div :for={item <- @order.items}>
            <dt>{item["quantity"]} × {item["name"]}</dt>
            <dd>{money(item["quantity"] * item["price_cents"], @order)}</dd>
          </div>
          <div :if={@order.delivery == "shipping"}>
            <dt>Shipping</dt>
            <dd>{money(@order.shipping_cents, @order)}</dd>
          </div>
          <div>
            <dt>Total</dt>
            <dd><strong>{money(@order.total_cents, @order)}</strong></dd>
          </div>
          <div :if={@order.refunded_cents > 0}>
            <dt>Refunded</dt>
            <dd>{money(@order.refunded_cents, @order)}</dd>
          </div>
          <div>
            <dt>Customer</dt>
            <dd phx-no-format>{Enum.join(Enum.reject([@order.name, @order.phone], &(&1 in [nil, ""])), "\n")}<br :if={@order.name || @order.phone} /><a :if={@order.email} href={"mailto:" <> URI.encode(@order.email, &(&1 == ?@ or URI.char_unreserved?(&1)))}>{@order.email}</a></dd>
          </div>
          <div>
            <dt>{if @order.delivery == "pickup", do: "Delivery", else: "Send to"}</dt>
            <dd :if={@order.delivery == "pickup"}>The customer picks it up</dd>
            <dd :if={@order.delivery != "pickup"} phx-no-format>{Enum.join(UserNotifier.address_lines(@order), "\n")}</dd>
          </div>
        </dl>
      </article>
    </.shell>
    """
  end
end
