defmodule MastheadWeb.ShopStripeTest do
  # The shop with the real provider, against a Stripe that answers from a script.
  use MastheadWeb.ConnCase

  alias Masthead.{Accounts, Modules, Orders, Products, Repo, Shop, Sites}

  @secret "whsec_connect"

  defmodule FakeStripe do
    import Plug.Conn
    def init(opts), do: opts

    def call(conn, test) do
      {:ok, body, conn} = read_body(conn)
      send(test, {conn.method, conn.request_path, Map.new(conn.req_headers), decoded(conn, body)})
      {status, answer} = answer(conn.method, conn.request_path)

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(status, Jason.encode!(answer))
    end

    defp decoded(conn, body) do
      if get_req_header(conn, "content-type") == ["application/json"] and body != "",
        do: Jason.decode!(body),
        else: URI.decode_query(body)
    end

    defp answer("POST", "/v2/core/accounts"), do: {200, %{id: "acct_1"}}
    defp answer("POST", "/v2/core/account_links"), do: {200, %{url: "https://connect"}}

    defp answer("GET", "/v2/core/accounts/acct_1") do
      status = %{capabilities: %{card_payments: %{status: "active"}}}
      {200, %{id: "acct_1", configuration: %{merchant: status}}}
    end

    defp answer("POST", "/v1/checkout/sessions"), do: {200, %{id: "cs_1", url: "https://pay"}}
    defp answer("POST", "/v1/checkout/sessions/cs_1/expire"), do: {200, %{}}

    defp answer("GET", "/v1/checkout/sessions/cs_1"),
      do: {200, %{id: "cs_1", status: "open", payment_status: "unpaid"}}

    defp answer("POST", "/v1/refunds"), do: {402, %{error: %{message: "Balance too low"}}}
  end

  setup do
    Masthead.Themes.Seed.run()

    {:ok, server} =
      Bandit.start_link(plug: {FakeStripe, self()}, port: 0, ip: :loopback, startup_log: false)

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    Application.put_env(:masthead, :stripe_api, "http://127.0.0.1:#{port}")
    Application.put_env(:masthead, :shop_payments, Masthead.Shop.Stripe)
    System.put_env("STRIPE_SECRET_KEY", "sk_test")
    System.put_env("STRIPE_CONNECT_WEBHOOK_SECRET", @secret)
    System.put_env("FEATURES", "modules,ecommerce")

    on_exit(fn ->
      Application.delete_env(:masthead, :stripe_api)
      Application.put_env(:masthead, :shop_payments, Masthead.Shop.Local)

      for name <- ~w(STRIPE_SECRET_KEY STRIPE_CONNECT_WEBHOOK_SECRET FEATURES),
          do: System.delete_env(name)
    end)

    n = System.unique_integer([:positive])

    {:ok, user} =
      Accounts.register_user(%{"email" => "ss-#{n}@example.com", "password" => "password1234"})

    {:ok, site} = Sites.create_site(%{"slug" => "ss#{n}", "name" => "Bakery"}, user)
    {:ok, _} = Modules.gift(site, "ecommerce", 1)
    {:ok, "https://connect"} = Shop.connect_url(site, "https://back")
    :ok = Shop.refresh_account(site)

    {:ok, _} =
      Shop.update_settings(site, %{
        "email" => "a@b.test",
        "shipping" => true,
        "shipping_price" => "5",
        "countries" => ["BE", "NL"]
      })

    product = %{"name" => "Cake", "price" => "12.50", "stock" => 5, "published" => true}
    {:ok, cake} = Products.create_product(site, product)
    %{site: site, cake: cake}
  end

  defp order(site, cake) do
    {:ok, order, "https://pay"} = Orders.place(site, %{"#{cake.id}" => 2}, "shipping", "visitor")
    order
  end

  defp webhook(event, secret \\ @secret) do
    body = Jason.encode!(event)
    now = System.system_time(:second)
    mac = :crypto.mac(:hmac, :sha256, secret, "#{now}.#{body}") |> Base.encode16(case: :lower)

    build_conn()
    |> put_req_header("stripe-signature", "t=#{now},v1=#{mac}")
    |> put_req_header("content-type", "application/json")
    |> post("/webhooks/shop", body)
  end

  defp session(order, changes \\ %{}) do
    Map.merge(
      %{
        "id" => "cs_1",
        "client_reference_id" => order.token,
        "status" => "complete",
        "payment_status" => "paid",
        "payment_intent" => "pi_1",
        "customer_details" => %{
          "name" => "Billing",
          "email" => "sam@example.com",
          "phone" => "+31"
        },
        "collected_information" => %{
          "shipping_details" => %{
            "name" => "Sam",
            "address" => %{"line1" => "Lane 2", "country" => "NL"}
          }
        }
      },
      changes
    )
  end

  defp event(type, object, account \\ "acct_1"),
    do: %{"type" => type, "account" => account, "data" => %{"object" => object}}

  test "opens an account that carries its own fees and losses", %{site: site} do
    assert_received {"POST", "/v2/core/accounts", headers, body}
    assert headers["stripe-version"] =~ ~r/^\d{4}-\d\d-\d\d\./
    assert body["dashboard"] == "full"
    responsibilities = body["defaults"]["responsibilities"]
    assert responsibilities == %{"fees_collector" => "stripe", "losses_collector" => "stripe"}

    assert_received {"POST", "/v2/core/account_links", _headers, link}
    assert link["use_case"]["account_onboarding"]["return_url"] == "https://back"

    {:ok, _url} = Shop.connect_url(site, "https://back")
    refute_received {"POST", "/v2/core/accounts", _headers, _body}
  end

  test "asks for the payment on the shop's own account", %{site: site, cake: cake} do
    order = order(site, cake)
    assert_received {"POST", "/v1/checkout/sessions", headers, body}
    assert headers["stripe-account"] == "acct_1"
    assert headers["idempotency-key"] =~ order.token
    assert body["mode"] == "payment"
    assert body["client_reference_id"] == order.token
    assert body["line_items[0][quantity]"] == "2"
    assert body["line_items[0][price_data][unit_amount]"] == "1250"
    assert body["line_items[0][price_data][currency]"] == "eur"
    assert body["shipping_address_collection[allowed_countries][1]"] == "NL"
    assert body["shipping_options[0][shipping_rate_data][fixed_amount][amount]"] == "500"
    assert body["success_url"] =~ "/shop/orders/" <> order.token
    refute Enum.any?(Map.keys(body), &(&1 =~ "application_fee"))
    assert String.to_integer(body["expires_at"]) - System.system_time(:second) >= 30 * 60
  end

  test "the webhook settles the order, however often it comes", %{site: site, cake: cake} do
    order = order(site, cake)
    event = event("checkout.session.completed", session(order))
    assert webhook(event).status == 200
    assert webhook(event).status == 200

    assert %{status: "paid", payment_id: "pi_1", name: "Sam", phone: "+31"} =
             order = Repo.reload!(order)

    assert order.address["line1"] == "Lane 2"
    assert Repo.reload!(cake).stock == 3
  end

  test "a payment that takes days is only paid when it is", %{site: site, cake: cake} do
    order = order(site, cake)
    unpaid = session(order, %{"payment_status" => "unpaid"})
    webhook(event("checkout.session.completed", unpaid))
    assert Repo.reload!(order).status == "pending"
    webhook(event("checkout.session.async_payment_failed", unpaid))
    assert Repo.reload!(order).status == "canceled"
    assert Repo.reload!(cake).stock == 5
  end

  test "a forged webhook does nothing", %{site: site, cake: cake} do
    order = order(site, cake)
    event = event("checkout.session.completed", session(order))
    assert webhook(event, "whsec_wrong").status == 400
    # Signed by Stripe, but about a payment on somebody else's account.
    assert webhook(%{event | "account" => "acct_other"}).status == 200
    assert webhook(Map.delete(event, "account")).status == 200
    assert Repo.reload!(order).status == "pending"
  end

  test "a refund made at Stripe is noted, a refused one is not", %{site: site, cake: cake} do
    order = order(site, cake)
    webhook(event("checkout.session.completed", session(order)))
    order = Repo.reload!(order)
    assert {:error, "Balance too low"} = Orders.refund(order)
    assert Repo.reload!(order).status == "paid"

    charge = %{"payment_intent" => "pi_1", "amount_refunded" => 1000}
    webhook(event("charge.refunded", charge))
    assert %{status: "paid", refunded_cents: 1000} = Repo.reload!(order)
    webhook(event("charge.refunded", %{charge | "amount_refunded" => 3000}))
    assert %{status: "refunded", refunded_cents: 3000} = Repo.reload!(order)
  end

  test "when Stripe can't be asked, nothing stays reserved", %{site: site, cake: cake} do
    System.delete_env("STRIPE_SECRET_KEY")

    assert {:error, "Paying doesn't work" <> _} =
             Orders.place(site, %{"#{cake.id}" => 2}, "pickup", "v")

    assert Repo.reload!(cake).stock == 5
  end
end
