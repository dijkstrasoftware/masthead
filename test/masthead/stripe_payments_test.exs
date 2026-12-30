defmodule Masthead.StripePaymentsTest do
  use ExUnit.Case

  alias Masthead.Payments.Stripe

  # A Stripe that answers from a script and says what it was asked.
  defmodule FakeStripe do
    import Plug.Conn
    def init(opts), do: opts

    def call(conn, test) do
      {:ok, body, conn} = read_body(conn)
      "/v1" <> path = conn.request_path
      send(test, {conn.method, path, URI.decode_query(body)})
      {status, answer} = answer(conn.method, path)

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(status, Jason.encode!(answer))
    end

    defp answer("GET", "/products/masthead_module_products"),
      do: {404, %{error: %{message: "none"}}}

    defp answer("GET", "/products/" <> id), do: {200, %{id: id}}
    defp answer("POST", "/products"), do: {200, %{}}
    defp answer("POST", "/checkout/sessions"), do: {200, %{url: "https://checkout"}}

    defp answer("POST", "/subscriptions/sub_unpaid") do
      {200,
       Map.merge(sub(), %{
         pending_update: %{},
         latest_invoice: %{hosted_invoice_url: "https://pay"}
       })}
    end

    defp answer(_method, "/subscriptions/sub_other"), do: {200, %{id: "sub_other", metadata: %{}}}
    defp answer(_method, "/subscriptions/" <> _id), do: {200, sub()}

    defp sub do
      %{
        id: "sub_1",
        status: "active",
        customer: "cus_1",
        cancel_at_period_end: false,
        metadata: %{site_id: "7", plan: "monthly"},
        items: %{
          data: [
            %{id: "si_1", current_period_end: 1_900_000_000, price: %{product: "prod_old"}},
            %{
              id: "si_2",
              current_period_end: 1_900_000_000,
              price: %{product: "masthead_module_products"}
            }
          ]
        }
      }
    end
  end

  setup do
    {:ok, server} =
      Bandit.start_link(plug: {FakeStripe, self()}, port: 0, ip: :loopback, startup_log: false)

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    Application.put_env(:masthead, :stripe_api, "http://127.0.0.1:#{port}")
    System.put_env("STRIPE_SECRET_KEY", "sk_test")

    on_exit(fn ->
      Application.delete_env(:masthead, :stripe_api)
      System.delete_env("STRIPE_SECRET_KEY")
    end)
  end

  defp line(product) do
    %{
      product_id: product,
      product_name: "Products",
      amount: 500,
      currency: "eur",
      interval: "month"
    }
  end

  defp checkout(product) do
    params = %{site_id: 7, plan: "monthly", customer_id: nil, return_url: "https://back"}
    Stripe.checkout_url(Map.merge(line(product), params))
  end

  test "a module's checkout uses its own product, made on first use" do
    assert {:ok, "https://checkout"} = checkout("masthead_module_products")

    assert_received {"POST", "/products",
                     %{"id" => "masthead_module_products", "name" => "Products"}}

    assert_received {"POST", "/checkout/sessions", body}
    assert body["line_items[0][price_data][product]"] == "masthead_module_products"
    assert body["subscription_data[metadata][site_id]"] == "7"
  end

  test "the license's checkout is what it was before modules" do
    assert {:ok, _url} = checkout("masthead_license")
    refute_received {_method, "/products" <> _, _body}
    assert_received {"POST", "/checkout/sessions", body}
    assert body["line_items[0][price_data][product_data][name]"] == "Products"
    refute Map.has_key?(body, "line_items[0][price_data][product]")
  end

  test "reads a subscription with its lines" do
    assert {:ok, %{site_id: 7, plan: "monthly", items: items}} =
             Stripe.fetch_subscription("sub_1")

    assert items == [
             %{id: "si_1", product: "prod_old"},
             %{id: "si_2", product: "masthead_module_products"}
           ]

    assert {:error, _} = Stripe.fetch_subscription("sub_other")
  end

  test "a line that is charged now only comes on when it is paid" do
    assert {:ok, _sub} =
             Stripe.update_subscription("sub_1", %{
               add: line("masthead_module_x"),
               charge_now: true
             })

    assert_received {"POST", "/subscriptions/sub_1", body}
    assert body["items[0][price_data][unit_amount]"] == "500"
    assert body["items[0][price_data][recurring][interval]"] == "month"
    assert body["payment_behavior"] == "pending_if_incomplete"
    assert body["proration_behavior"] == "always_invoice"
  end

  test "an unfinished payment leads to the invoice's page" do
    changes = %{add: line("masthead_module_x"), charge_now: true}
    assert {:pay, "https://pay"} = Stripe.update_subscription("sub_unpaid", changes)
  end

  test "removing and adding in one go charges nothing" do
    changes = %{add: line("masthead_module_x"), remove: ["si_1"], ending: false}
    assert {:ok, _sub} = Stripe.update_subscription("sub_1", changes)

    assert_received {"POST", "/subscriptions/sub_1", body}
    assert body["items[0][id]"] == "si_1" and body["items[0][deleted]"] == "true"
    assert body["items[1][price_data][product]"] == "masthead_module_x"
    assert body["cancel_at_period_end"] == "false"
    assert body["proration_behavior"] == "none"
    refute Map.has_key?(body, "payment_behavior")
  end
end
