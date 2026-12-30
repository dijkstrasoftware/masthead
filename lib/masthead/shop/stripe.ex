defmodule Masthead.Shop.Stripe do
  @moduledoc """
  Shop payments with Stripe Connect. A shop's account is an ordinary Stripe account
  with its own dashboard, made with Accounts v2, where Stripe itself settles fees and
  losses. Payments are direct charges: made on that account, with it as the seller.

  Needs, besides `STRIPE_SECRET_KEY`, Connect switched on in the Stripe dashboard and
  `STRIPE_CONNECT_WEBHOOK_SECRET`: of a webhook to `/webhooks/shop` that listens to
  *connected accounts*, for `checkout.session.*` and `charge.refunded`.
  """
  @behaviour Masthead.Shop

  import Masthead.Payments.StripeApi

  # The least Stripe allows.
  @minutes_to_pay 30

  @impl true
  def create_account(params) do
    body = %{
      display_name: params.name,
      dashboard: "full",
      configuration: %{merchant: %{capabilities: %{card_payments: %{requested: true}}}},
      defaults: %{
        profile: %{business_url: params.url},
        responsibilities: %{fees_collector: "stripe", losses_collector: "stripe"}
      },
      metadata: %{site_id: to_string(params.site_id)}
    }

    with {:ok, %{"id" => id}} <- post_v2("/v2/core/accounts", body), do: {:ok, id}
  end

  @impl true
  def account_url(account_id, return_url) do
    body = %{
      account: account_id,
      use_case: %{
        type: "account_onboarding",
        account_onboarding: %{
          configurations: ["merchant"],
          return_url: return_url,
          refresh_url: return_url
        }
      }
    }

    with {:ok, %{"url" => url}} <- post_v2("/v2/core/account_links", body), do: {:ok, url}
  end

  @impl true
  def account_ready?(account_id) do
    path = "/v2/core/accounts/#{account_id}?include[0]=configuration.merchant"
    status = ~w(configuration merchant capabilities card_payments status)
    with {:ok, account} <- get_v2(path), do: {:ok, get_in(account, status) == "active"}
  end

  @impl true
  def create_checkout(order) do
    opts = [account: order.account_id, once: "order-" <> order.token]

    with {:ok, %{"id" => id, "url" => url}} <-
           post("/checkout/sessions", checkout_params(order), opts),
         do: {:ok, %{id: id, url: url}}
  end

  @doc false
  def checkout_params(order) do
    expires_at = System.system_time(:second) + @minutes_to_pay * 60 + 30

    [
      {"mode", "payment"},
      {"client_reference_id", order.token},
      {"success_url", order.success_url},
      {"cancel_url", order.cancel_url},
      {"expires_at", to_string(expires_at)},
      {"phone_number_collection[enabled]", "true"},
      {"payment_intent_data[description]", order.description}
    ] ++ item_params(order) ++ delivery_params(order)
  end

  defp item_params(order) do
    for {item, index} <- Enum.with_index(order.items),
        {name, value} <- [
          {"[quantity]", to_string(item["quantity"])},
          {"[price_data][currency]", String.downcase(order.currency)},
          {"[price_data][unit_amount]", to_string(item["price_cents"])},
          {"[price_data][product_data][name]", item["name"]}
        ],
        do: {"line_items[#{index}]" <> name, value}
  end

  defp delivery_params(%{delivery: "shipping"} = order) do
    countries =
      for {code, index} <- Enum.with_index(order.countries),
          do: {"shipping_address_collection[allowed_countries][#{index}]", code}

    rate = "shipping_options[0][shipping_rate_data]"

    countries ++
      [
        {rate <> "[type]", "fixed_amount"},
        {rate <> "[display_name]", "Shipping"},
        {rate <> "[fixed_amount][amount]", to_string(order.shipping_cents)},
        {rate <> "[fixed_amount][currency]", String.downcase(order.currency)}
      ]
  end

  # Without an address to ship to, the name comes from the billing details.
  defp delivery_params(_pickup), do: [{"billing_address_collection", "auto"}]

  @impl true
  def fetch_checkout(order) do
    path = "/checkout/sessions/" <> order.checkout_id
    with {:ok, session} <- get(path, account: order.account_id), do: {:ok, checkout(session)}
  end

  @impl true
  def expire_checkout(order) do
    path = "/checkout/sessions/#{order.checkout_id}/expire"
    with {:ok, _session} <- post(path, [], account: order.account_id), do: :ok
  end

  @impl true
  def refund(order) do
    # No idempotency key: it would repeat a refusal, such as for a balance that is too
    # low, for a day. Stripe itself refuses to give back more than was paid.
    params = [{"payment_intent", order.payment_id}]
    with {:ok, _refund} <- post("/refunds", params, account: order.account_id), do: :ok
  end

  @impl true
  def parse_event(raw_body, headers) do
    with {:ok, event} <- verified(raw_body, headers, "STRIPE_CONNECT_WEBHOOK_SECRET"),
         do: normalize(event)
  end

  # Some payments are only known to have succeeded or failed days later.
  defp normalize(%{"type" => "checkout.session.async_payment_failed"} = event),
    do: checkout_event(event, %{status: :failed})

  defp normalize(%{"type" => "checkout.session." <> _, "data" => %{"object" => session}} = event),
    do: checkout_event(event, checkout(session))

  defp normalize(%{
         "type" => "charge.refunded",
         "account" => account,
         "data" => %{"object" => %{"payment_intent" => payment_id, "amount_refunded" => cents}}
       })
       when is_binary(payment_id),
       do: {:ok, {:refunded, account, payment_id, cents}}

  defp normalize(_event), do: :ignore

  defp checkout_event(%{"account" => account, "data" => %{"object" => session}}, checkout) do
    case session["client_reference_id"] do
      token when is_binary(token) -> {:ok, {:checkout, account, token, checkout}}
      _ -> :ignore
    end
  end

  # An event of our own account isn't about a shop.
  defp checkout_event(_event, _checkout), do: :ignore

  defp checkout(%{"payment_status" => "paid"} = session),
    do: %{status: :paid, payment_id: session["payment_intent"], customer: customer(session)}

  defp checkout(%{"status" => "complete"}), do: %{status: :processing}
  defp checkout(%{"status" => "expired"}), do: %{status: :failed}
  defp checkout(_session), do: %{status: :open}

  defp customer(session) do
    details = session["customer_details"] || %{}
    shipping = get_in(session, ["collected_information", "shipping_details"]) || %{}

    %{
      "name" => shipping["name"] || details["name"],
      "email" => details["email"],
      "phone" => details["phone"],
      "address" => shipping["address"]
    }
  end
end
