defmodule MastheadWeb.ShopTest do
  use MastheadWeb.ConnCase
  use Oban.Testing, repo: Masthead.Repo

  import Phoenix.LiveViewTest

  alias Masthead.{Accounts, Content, Modules, Orders, Products, Repo, Shop, Sites}
  alias Masthead.CLI.{Instructions, Tools}
  alias Masthead.Shop.Order
  alias Masthead.Workers.{Email, SettleOrder}

  setup %{conn: conn} do
    Masthead.Themes.Seed.run()
    System.put_env("FEATURES", "modules,ecommerce")
    on_exit(fn -> System.delete_env("FEATURES") end)

    user = new_user()
    site = new_site(user)
    open_shop(site)

    {:ok, cake} =
      Products.create_product(site, %{
        "name" => "Lemon cake",
        "price" => "12.50",
        "stock" => 3,
        "published" => true
      })

    conn = conn |> Plug.Test.init_test_session(%{}) |> put_session(:user_id, user.id)
    %{conn: conn, user: user, site: site, cake: cake}
  end

  defp new_user do
    n = System.unique_integer([:positive])

    {:ok, user} =
      Accounts.register_user(%{"email" => "shop-#{n}@example.com", "password" => "password1234"})

    user |> Ecto.Changeset.change(confirmed_at: DateTime.utc_now(:second)) |> Repo.update!()
  end

  defp new_site(user) do
    slug = "shop#{System.unique_integer([:positive])}"
    {:ok, site} = Sites.create_site(%{"slug" => slug, "name" => "Bakery"}, user)
    site
  end

  defp open_shop(site) do
    {:ok, _} = Modules.gift(site, "ecommerce", 12)
    {:ok, _url} = Shop.connect_url(site, "https://back")
    :ok = Shop.refresh_account(site)

    {:ok, _row} =
      Shop.update_settings(site, %{
        "email" => "hi@bakery.test",
        "shipping" => true,
        "shipping_price" => "4,95",
        "pickup_info" => "Main Street 1"
      })
  end

  # ---- a customer, whose session goes along from page to page ----

  defp customer(site, agent \\ "Firefox"),
    do:
      build_conn() |> Map.put(:host, "#{site.slug}.lvh.me") |> put_req_header("user-agent", agent)

  defp again(conn), do: conn |> recycle(~w(user-agent)) |> Map.put(:host, conn.host)

  defp add(conn, product, quantity \\ "1"),
    do:
      conn
      |> post("/shop/cart/add", %{"product" => product.slug, "quantity" => quantity})
      |> again()

  defp pay(conn, delivery \\ "pickup"),
    do: post(conn, "/shop/cart", %{"next" => "pay", "delivery" => delivery})

  defp order_of(conn), do: Repo.get_by!(Order, token: conn |> redirected_to() |> Path.basename())

  defp bought(site, product, quantity \\ "1", delivery \\ "pickup"),
    do: site |> customer() |> add(product, quantity) |> pay(delivery) |> order_of()

  defp paid(order, customer \\ %{}) do
    base = %{"name" => "Sam <b>", "email" => "sam@example.com", "phone" => nil, "address" => nil}

    Orders.settle(order, %{
      status: :paid,
      payment_id: "pi_#{order.id}",
      customer: Map.merge(base, customer)
    })
  end

  defp stock(product), do: Repo.reload!(product).stock

  defp emails, do: for(job <- all_enqueued(worker: Email), do: job.args)
  defp emails_to(address), do: Enum.filter(emails(), &(&1["to"] == address))

  # ---- buying ----

  test "a customer buys something", %{site: site, cake: cake, user: user} do
    page = site |> customer() |> get("/products/lemon-cake") |> html_response(200)
    assert page =~ "Add to cart"

    conn = site |> customer() |> add(cake, "2")
    cart = conn |> get("/shop/cart") |> html_response(200)
    assert cart =~ "€25"
    assert cart =~ "Order and pay"
    assert cart =~ "Shipping, €4.95 (to Netherlands)"
    assert cart =~ "Pick it up, free: Main Street 1"

    conn = pay(conn, "shipping")
    order = order_of(conn)
    assert %{status: "pending", number: 1001, total_cents: 2995, shipping_cents: 495} = order
    assert stock(cake) == 1
    assert emails() == []

    waiting = conn |> again() |> get("/shop/orders/#{order.token}")
    assert html_response(waiting, 200) =~ "haven&#39;t received your payment"

    address = %{
      "line1" => "Lane 2",
      "postal_code" => "1234 AB",
      "city" => "Utrecht",
      "country" => "NL"
    }

    assert %{status: "paid"} = paid(order, %{"address" => address})
    assert stock(cake) == 1

    thanks = waiting |> again() |> get("/shop/orders/#{order.token}")
    html = html_response(thanks, 200)
    assert html =~ "Your order is paid"
    refute html =~ "sam@example.com"
    refute html =~ "Lane 2"
    assert get_resp_header(thanks, "cache-control") == ["private, no-store"]
    assert thanks |> again() |> get("/shop/cart") |> html_response(200) =~ "Your cart is empty"

    assert [mail] = emails_to("sam@example.com")
    assert mail["from_name"] == "Bakery"
    assert mail["reply_to"] == "hi@bakery.test"
    assert mail["text_body"] =~ "2 × Lemon cake: €25"
    assert mail["text_body"] =~ "Lane 2, 1234 AB Utrecht"
    assert [%{"html_body" => body}] = emails_to(user.email)
    assert body =~ "Sam &lt;b&gt;"
  end

  test "the confirmation leaves in the shop's name, and answers go to the shop" do
    args = %{"to" => "a@b.c", "subject" => "s", "text_body" => "t", "html_body" => "h"}
    :ok = perform_job(Email, Map.merge(args, %{"from_name" => "Bakery", "reply_to" => "x@y.z"}))
    assert_received {:email, %{from: {"Bakery", address}, reply_to: {"", "x@y.z"}}}
    :ok = perform_job(Email, args)
    assert_received {:email, %{from: {_masthead, ^address}, reply_to: nil}}
  end

  test "the cart changes, and shrugs at nonsense", %{site: site, cake: cake} do
    conn = site |> customer() |> add(cake)
    id = to_string(cake.id)

    change = fn conn, params -> conn |> post("/shop/cart", params) |> again() end
    show = fn conn -> conn |> get("/shop/cart") |> html_response(200) end

    conn = change.(conn, %{"quantity" => %{id => "3"}})
    assert show.(conn) =~ "€37.50"
    assert show.(change.(conn, %{"quantity" => %{id => "4"}})) =~ "Only 3 left"

    assert show.(change.(conn, %{"quantity" => %{id => "x", "y" => "1", "999" => "1"}})) =~
             "€37.50"

    assert show.(change.(conn, %{"quantity" => id, "remove" => [id]})) =~ "€37.50"
    assert show.(change.(conn, %{"quantity" => %{id => "3"}, "remove" => id})) =~ "cart is empty"
    assert show.(add(customer(site), cake, "-1")) =~ "cart is empty"
    assert show.(add(customer(site), %{slug: "nope"})) =~ "cart is empty"
  end

  test "what can't be bought isn't", %{site: site, cake: cake, user: user} do
    refuse = fn conn, delivery -> conn |> pay(delivery) |> html_response(422) end
    conn = site |> customer() |> add(cake)

    assert refuse.(customer(site), "pickup") =~ "cart is empty"
    assert refuse.(conn, "drone") =~ "Choose how"

    {:ok, _} = Products.update_product(cake, %{"available" => false})
    assert refuse.(conn, "pickup") =~ "sold out"
    {:ok, _} = Products.update_product(Repo.reload!(cake), %{"available" => true, "price" => ""})
    assert refuse.(conn, "pickup") =~ "cart is empty"

    # Something of another site doesn't come along in a cart either.
    other = new_site(user)
    open_shop(other)
    assert other |> customer() |> add(cake) |> refuse.("pickup") =~ "cart is empty"
    assert Repo.aggregate(Order, :count) == 0
  end

  test "a shop that isn't ready sells nothing", %{site: site, cake: cake} do
    conn = site |> customer() |> add(cake)
    {:ok, _} = Shop.disconnect(site)

    refute site |> customer() |> get("/products/lemon-cake") |> html_response(200) =~
             "Add to cart"

    assert conn |> pay() |> html_response(422) =~ "closed"
    assert stock(cake) == 3
  end

  test "without the module there is no shop", %{user: user} do
    site = new_site(user)
    {:ok, _} = Modules.gift(site, "products", 1)
    assert site |> customer() |> get("/shop/cart") |> html_response(404)
    assert site |> customer() |> post("/shop/cart", %{"next" => "pay"}) |> html_response(404)
  end

  # ---- stock ----

  test "the last one is sold once, and comes back when it isn't paid", %{site: site, cake: cake} do
    first = site |> customer() |> add(cake, "3")
    late = site |> customer("Chrome") |> add(cake)
    order = first |> pay() |> order_of()
    assert stock(cake) == 0
    assert late |> pay() |> html_response(422) =~ "sold out"

    assert %{status: "canceled"} = Orders.settle(order, %{status: :failed})
    assert %{status: "canceled"} = Orders.settle(order, %{status: :failed})
    assert stock(cake) == 3
    assert late |> pay() |> redirected_to() =~ "/dev/shop-checkout/"
  end

  test "coming back without paying orders anew, with the same stock", %{site: site, cake: cake} do
    conn = site |> customer() |> add(cake, "3") |> pay()
    first = order_of(conn)
    refute conn |> again() |> get("/shop/cart") |> html_response(200) =~ "Sold out"

    second = conn |> again() |> pay() |> order_of()
    assert second.number == first.number + 1
    assert Repo.reload!(first).status == "canceled"
    assert stock(cake) == 0
  end

  test "a payment that wins from its cancellation counts, once", %{site: site, cake: cake} do
    order = bought(site, cake, "2")
    Orders.settle(order, %{status: :failed})
    assert %{status: "paid"} = paid(order)
    assert %{status: "paid"} = paid(order)
    assert %{status: "paid"} = Orders.settle(order, %{status: :failed})
    assert stock(cake) == 1
    assert [_only_one] = emails_to("sam@example.com")
  end

  test "one visitor can't reserve everything", %{site: site, cake: cake} do
    {:ok, _} = Products.update_product(cake, %{"stock" => 100})
    for _ <- 1..5, do: bought(site, cake)
    assert site |> customer() |> add(cake) |> pay() |> html_response(422) =~ "several unpaid"
    assert bought_by_another(site, cake).status == "pending"
  end

  defp bought_by_another(site, cake),
    do: site |> customer("Chrome") |> add(cake) |> pay() |> order_of()

  test "an order nobody told us about is settled anyway", %{site: site, cake: cake} do
    order = bought(site, cake)
    assert_enqueued(worker: SettleOrder, args: %{order_id: order.id})
    assert {:snooze, _} = perform_job(SettleOrder, %{order_id: order.id})

    long_ago = DateTime.add(DateTime.utc_now(:second), -1, :hour)
    order |> Ecto.Changeset.change(inserted_at: long_ago) |> Repo.update!()
    assert :ok = perform_job(SettleOrder, %{order_id: order.id})
    assert Repo.reload!(order).status == "canceled"
    assert stock(cake) == 3
    assert :ok = perform_job(SettleOrder, %{order_id: order.id})
    assert :ok = perform_job(SettleOrder, %{order_id: 0})
  end

  test "orders are numbered per site", %{site: site, cake: cake, user: user} do
    assert bought(site, cake).number == 1001
    other = new_site(user)
    open_shop(other)

    {:ok, bun} =
      Products.create_product(other, %{"name" => "Bun", "price" => "1", "published" => true})

    assert bought(other, bun).number == 1001
    order = bought(site, cake)
    assert order.number == 1002
    assert other |> customer() |> get("/shop/orders/#{order.token}") |> html_response(404)
  end

  # ---- the owner ----

  test "the owner sends an order", %{conn: conn, site: site, cake: cake} do
    unpaid = bought(site, cake)
    order = site |> bought_by_another(cake) |> paid()

    {:ok, view, html} = live(conn, "/#{site.slug}/orders")
    assert html =~ "Sam &lt;b&gt;"
    refute has_element?(view, "#order-#{unpaid.id}")
    assert has_element?(view, ".module-nav .nav-badge", "1")

    assert_raise Ecto.NoResultsError, fn -> live(conn, "/#{site.slug}/orders/#{unpaid.id}") end

    {:ok, view, _html} = live(conn, "/#{site.slug}/orders/#{order.id}")
    refute has_element?(view, "button", "Delete")
    view |> element("button", "Ready to pick up") |> render_click()
    assert Repo.reload!(order).status == "fulfilled"
    assert Enum.any?(emails_to("sam@example.com"), &(&1["subject"] =~ "is ready"))

    view |> element("button", "Delete") |> render_click()
    assert_redirect(view, "/#{site.slug}/orders?show=all")
    refute Repo.reload(order)
  end

  test "the owner refunds an order", %{conn: conn, site: site, cake: cake} do
    order = site |> bought(cake, "2") |> paid()
    {:ok, view, _html} = live(conn, "/#{site.slug}/orders/#{order.id}")
    assert view |> element("button", "Refund") |> render_click() =~ "Refunded"
    assert %{status: "refunded", refunded_cents: 2500} = Repo.reload!(order)
    assert stock(cake) == 3
    assert {:error, _} = Orders.refund(Repo.reload!(order))
    assert Enum.any?(emails_to("sam@example.com"), &(&1["subject"] =~ "Refund"))
  end

  test "orders stay readable when the module is off", %{conn: conn, site: site, cake: cake} do
    order = site |> bought(cake) |> paid()

    site
    |> Modules.fetch("ecommerce")
    |> Ecto.Changeset.change(status: "canceled")
    |> Repo.update!()

    {:ok, _view, html} = live(conn, "/#{site.slug}/orders")
    assert html =~ "Ecommerce is off"
    assert {:ok, _view, _html} = live(conn, "/#{site.slug}/orders/#{order.id}")

    assert site |> customer() |> get("/shop/orders/#{order.token}") |> html_response(200) =~
             "paid"

    assert {:error, {:redirect, _}} = live(conn, "/#{site.slug}/shop")
  end

  test "a stranger sees nothing", %{site: site, cake: cake, conn: conn} do
    order = site |> bought(cake) |> paid()
    stranger = conn |> put_session(:user_id, new_user().id)

    for path <- ["orders", "orders/#{order.id}", "shop"],
        do:
          assert({:error, {:redirect, %{to: "/sites"}}} = live(stranger, "/#{site.slug}/#{path}"))
  end

  test "the owner sets the shop up", %{conn: conn, user: user} do
    site = new_site(user)
    {:ok, _} = Modules.gift(site, "ecommerce", 1)
    {:ok, view, _html} = live(conn, "/#{site.slug}/shop")
    assert has_element?(view, "#shop-missing li", "Stripe")

    view |> element("button", "Connect Stripe") |> render_click()
    {:ok, view, _html} = live(conn, "/#{site.slug}/shop")
    assert has_element?(view, ".pill-ok", "Connected")

    save = &(view |> form("#shop-settings", shop: &1) |> render_submit())
    html = save.(%{"email" => "nonsense", "shipping_price" => "lots"})
    assert html =~ "look like an email"
    assert html =~ "nonsense"
    refute Shop.open?(site)

    save.(%{
      "email" => "me@shop.test",
      "shipping" => "true",
      "shipping_price" => "5",
      "countries" => ["BE", "NL"]
    })

    assert has_element?(view, "#shop-open")
    assert %{"shipping_cents" => 500, "countries" => ["BE", "NL"]} = Shop.settings(site)
    assert Shop.open?(site)
  end

  test "it brings Products along", %{conn: conn, site: site} do
    assert Modules.on?(site, "products")
    {:ok, view, _html} = live(conn, "/#{site.slug}/modules")
    assert has_element?(view, "#module-products", "Included in Ecommerce")
    {:ok, _row} = Products.update_settings(site, %{"title" => "Sweets"})
    assert Products.settings(site)["title"] == "Sweets"
    assert {:ok, _view, _html} = live(conn, "/#{site.slug}/products")
  end

  test "it is coming soon until its own feature is on", %{site: site, conn: conn, user: user} do
    System.put_env("FEATURES", "modules")
    refute Modules.for_sale?("ecommerce")
    refute Enum.any?(Modules.giftable(), &(&1.key == "ecommerce"))
    {:ok, view, _html} = live(conn, "/#{new_site(user).slug}/modules")
    assert has_element?(view, "#module-ecommerce", "Coming soon")
    refute "get_shop" in Enum.map(Tools.definitions(), & &1.name)
    # What a site has keeps working.
    assert Shop.open?(site)
  end

  test "an agent sets the shop up, but not the money", %{site: site, user: user} do
    call = fn tool, input -> Tools.call(site, user, tool, input) end
    page = %{"title" => "Terms", "slug" => "terms", "published" => true}
    {:ok, _} = Content.create_page(site.id, page)

    assert {:ok, shop} = call.("update_shop", %{"terms_page" => "terms", "shipping_price" => "6"})
    assert %{"open" => true, "missing" => [], "shipping_price" => "6.00"} = shop
    refute Enum.any?(Map.keys(shop), &(&1 =~ "account"))
    assert {:error, message} = call.("update_shop", %{"countries" => ["XX"], "pickup" => "yes"})
    assert message =~ "countries"
    assert {:error, _} = call.("update_shop", %{"account_id" => "acct_evil"})
    assert Shop.settings(site)["account_id"] == "local_#{site.id}"

    assert {:ok, %{stock: 9}} =
             call.("update_product", %{"product" => "lemon-cake", "stock" => 9})

    assert Instructions.text(site, user) =~ "update_shop"

    cart = site |> customer() |> add(Products.get_published(site.id, "lemon-cake"))
    assert cart |> get("/shop/cart") |> html_response(200) =~ ~s(<a href="/terms">Terms</a>)
  end
end
