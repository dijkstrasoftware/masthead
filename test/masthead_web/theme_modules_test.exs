defmodule MastheadWeb.ThemeModulesTest do
  @moduledoc """
  Modules shown by a theme: one with HTML of its own does all that Default does, a theme
  without support is kept apart from them, and older themes stay as they were.
  """
  use MastheadWeb.ConnCase
  use Oban.Testing, repo: Masthead.Repo

  import Phoenix.LiveViewTest

  alias Masthead.{
    Accounts,
    Billing,
    Bookings,
    Content,
    Forms,
    Licenses,
    Modules,
    Orders,
    Products
  }

  alias Masthead.{Repo, Shop, Sites, Themes}
  alias Masthead.CLI.Tools
  alias Masthead.Shop.Order
  alias Masthead.Themes.Package

  @layout "<title>{{ site.name }}</title>{{ content }}"
  @plain %{
    "theme.css" => "body {}",
    "templates/layout.liquid" => @layout,
    "templates/index.liquid" => "home",
    "templates/post.liquid" => "{{ post.body }}",
    "templates/page.liquid" => "{{ body_html }}",
    "templates/not_found.liquid" => "lost"
  }

  # Nothing of the HTML in here is like that of Default.
  @own %{
    "templates/layout.liquid" =>
      "{% if modules.ecommerce %}[{{ cart.count }} in {{ cart.url }}]{% endif %}{{ content }}",
    "templates/page.liquid" => """
    {{ body_html }}
    {% for block in page.page_options.blocks %}
      {% form block.form, class: "f", about: 'x"y' %}
        <b>{{ form.name | escape }}</b>{% if form.error %}<i>{{ form.error }}</i>{% endif %}
        {% for field in form.fields %}<input name="{{ field.name }}" title="{{ field.label | escape }}">{% endfor %}
        <button>go</button>
      {% endform %}
      {% for product in block.products %}<u>{{ product.name | escape }}</u>{% endfor %}
    {% endfor %}
    <s>{{ theme.tokens.pick.name }}</s>
    """,
    "templates/form.liquid" => """
    {% if form.sent %}<q>{{ form.success_message }}</q>{% endif %}
    {% form form %}<em>{{ form.error }}</em>
    {% for field in form.fields %}<input name="{{ field.name }}" value="{{ field.value | escape }}"><em>{{ field.error }}</em>{% endfor %}
    <small>{{ form.options.note }}</small>{% endform %}
    """,
    "templates/products.liquid" =>
      "{% for product in products %}<dt>{{ product.name }}</dt>{% endfor %}",
    "templates/product.liquid" => """
    <dl>{{ product.name }} {{ product.price }} {{ product.options.color }}</dl>
    {% add_to_cart product, id: "buy" %}<input name="quantity" value="1">{% endadd_to_cart %}
    """,
    "templates/cart.liquid" => """
    <em>{{ cart.error }}</em>
    {% update_cart cart %}{% for line in cart.lines %}<input name="{{ line.quantity_name }}" value="{{ line.quantity }}">{% endfor %}{% endupdate_cart %}
    {% checkout cart %}{% for delivery in cart.deliveries %}<input type="radio" name="delivery" value="{{ delivery.value }}">{% endfor %}{% endcheckout %}
    """,
    "templates/services.liquid" =>
      "{% for service in services %}<dt>{{ service.name }} {{ service.options.fee }}</dt>{% endfor %}",
    "templates/times.liquid" =>
      "{% for day in days %}{% for slot in day.times %}<var>{{ day.weekday }} {{ slot.url }}</var>{% endfor %}{% endfor %}",
    "templates/booking_form.liquid" => """
    {% book booking %}<em>{{ booking.error }}</em>
    {% for field in booking.fields %}<input name="{{ field.name }}" title="{{ field.label }}" value="{{ field.value }}">{% endfor %}{% endbook %}
    """,
    "templates/booking.liquid" =>
      "<dl>{{ booking.status }} {{ booking.at.time }}</dl>{% cancel_booking booking %}<button>x</button>{% endcancel_booking %}",
    "templates/order.liquid" => "<dl>{{ order.status }} {{ order.total }}</dl>"
  }

  setup %{conn: conn} do
    Themes.Seed.run()
    System.put_env("FEATURES", "modules,ecommerce,bookings")
    on_exit(fn -> System.delete_env("FEATURES") end)

    n = System.unique_integer([:positive])
    details = %{"email" => "tm-#{n}@example.com", "password" => "password1234"}
    {:ok, user} = Accounts.register_user(details)

    user =
      user |> Ecto.Changeset.change(confirmed_at: DateTime.utc_now(:second)) |> Repo.update!()

    {:ok, site} = Sites.create_site(%{"slug" => "tm#{n}", "name" => "Bakery"}, user)

    conn = conn |> Plug.Test.init_test_session(%{}) |> put_session(:user_id, user.id)
    %{conn: conn, user: user, site: site, n: n}
  end

  # ---- themes ----

  defp own_manifest(n, extra \\ %{}) do
    fields = [
      %{"key" => "form", "label" => "Form", "type" => "form"},
      %{"key" => "products", "label" => "Products", "type" => "products"}
    ]

    text = fn key, default ->
      %{"key" => key, "label" => key, "type" => "string", "default" => default}
    end

    Map.merge(
      %{
        "name" => "Own #{n}",
        "slug" => "own#{n}",
        "version" => "1.0.0",
        "render_version" => "v2",
        "modules" => ["forms", "products", "ecommerce", "bookings"],
        "tokens" => [
          %{"key" => "pick", "label" => "Pick", "type" => "product"},
          %{
            "key" => "form_texts",
            "label" => "Texts",
            "type" => "object",
            "fields" => [text.("required", "VERPLICHT")]
          },
          %{
            "key" => "booking_texts",
            "label" => "Texts",
            "type" => "object",
            "fields" => [text.("weekdays", "ma, di, wo, do, vr, za, zo"), text.("name", "Naam")]
          }
        ],
        "page_options" => [
          %{"key" => "blocks", "label" => "Blocks", "type" => "list", "fields" => fields}
        ],
        "form_options" => [text.("note", "note!")],
        "product_options" => [text.("color", "no color")],
        "service_options" => [text.("fee", "free")]
      },
      extra
    )
  end

  defp plain_manifest(n),
    do: %{
      "name" => "Plain #{n}",
      "slug" => "plain#{n}",
      "version" => "1.0.0",
      "render_version" => "v1"
    }

  defp install(user, manifest, files) do
    files = @plain |> Map.merge(files) |> Map.put("manifest.json", Jason.encode!(manifest))
    entries = for {name, content} <- files, do: {String.to_charlist(name), content}
    {:ok, {_name, zip}} = :zip.create(~c"theme.zip", entries, [:memory])
    path = Path.join(System.tmp_dir!(), "tm-#{System.unique_integer([:positive])}.zip")
    File.write!(path, zip)
    on_exit(fn -> File.rm(path) end)
    Package.install(path, user.id)
  end

  defp use_theme(site, theme) do
    {:ok, _} = Themes.install_theme(site, theme)
    Sites.update_settings(site, %{"theme_id" => theme.id})
  end

  defp plain_theme(%{user: user, n: n}) do
    {:ok, theme} = install(user, plain_manifest(n), %{})
    theme
  end

  defp own_site(%{user: user, site: site, n: n}) do
    {:ok, theme} = install(user, own_manifest(n), @own)
    {:ok, site} = use_theme(site, theme)
    site
  end

  # ---- a visitor ----

  defp visitor(site), do: %{build_conn() | host: "#{site.slug}.lvh.me"}
  defp again(conn), do: %{recycle(conn) | host: conn.host}

  defp contact(site, attrs \\ %{}) do
    fields = [%{"label" => "Email", "type" => "email", "required" => true}]
    form = Map.merge(%{"name" => "Contact", "slug" => "contact", "fields" => fields}, attrs)
    {:ok, form} = Forms.create_form(site, form)
    form
  end

  defp token(form) do
    shown = System.system_time(:second) - 60
    Phoenix.Token.sign(MastheadWeb.Endpoint, "module-form", {form.id, shown})
  end

  defp page(site, options) do
    attrs = %{"title" => "About", "slug" => "about", "published" => true, "body" => "Hi [form:x]"}
    {:ok, page} = Content.create_page(site.id, Map.put(attrs, "page_options", options))
    page
  end

  # ---- a theme with HTML of its own ----

  test "takes a message", context do
    site = own_site(context)
    {:ok, _} = Modules.add_free(site, "forms")
    form = contact(site)
    page(site, %{"blocks" => [%{"form" => to_string(form.id)}, %{"form" => "999999"}, %{}]})

    html = site |> visitor() |> get("/about") |> html_response(200)
    assert html =~ ~s(<form method="post" action="/forms/contact" class="f">)
    assert html =~ ~s(name="about" value="x&quot;y")
    assert html =~ ~s(<b>Contact</b>)
    assert length(String.split(html, "<form")) == 2
    # A shortcode is just text now.
    assert html =~ "[form:x]"

    send_form = fn email ->
      params = %{"token" => token(form), "website" => "", "f0" => email}
      site |> visitor() |> post("/forms/contact", params)
    end

    refused = html_response(send_form.(""), 422)
    assert refused =~ "<em>VERPLICHT</em>"
    assert refused =~ "<small>note!</small>"

    refused = html_response(send_form.(~s("><script>)), 422)
    assert refused =~ ~s(value="&quot;&gt;&lt;script&gt;")

    sent = send_form.("ann@example.com")
    assert sent |> again() |> get(redirected_to(sent)) |> html_response(200) =~ "<q>"
    assert [_message] = Forms.list_messages(form)
  end

  test "sells a product", context do
    site = own_site(context)
    {:ok, _} = Modules.gift(site, "ecommerce", 1)
    {:ok, _url} = Shop.connect_url(site, "https://back")
    :ok = Shop.refresh_account(site)
    {:ok, _} = Shop.update_settings(site, %{"email" => "a@b.test", "pickup_info" => "Here"})

    {:ok, cake} =
      Products.create_product(site, %{
        "name" => "Cake",
        "price" => "5",
        "published" => true,
        "product_options" => %{"color" => "yellow", "other" => "kept"}
      })

    {:ok, site} =
      Sites.update_settings(site, %{"theme_tokens" => %{"pick" => to_string(cake.id)}})

    page(site, %{"blocks" => [%{"products" => "all"}]})
    html = site |> visitor() |> get("/about") |> html_response(200)
    assert html =~ "[0 in /cart]"
    assert html =~ "<u>Cake</u>"
    assert html =~ "<s>Cake</s>"

    assert site |> visitor() |> get("/products") |> html_response(200) =~ "<dt>Cake</dt>"
    html = site |> visitor() |> get("/products/cake") |> html_response(200)
    assert html =~ "<dl>Cake €5 yellow</dl>"
    assert html =~ ~s(<form method="post" action="/cart/add" id="buy">)
    assert html =~ ~s(<input type="hidden" name="product" value="cake">)

    conn = site |> visitor() |> post("/cart/add", %{"product" => "cake", "quantity" => "2"})
    conn = conn |> again() |> get("/cart")
    html = html_response(conn, 200)
    assert html =~ "[2 in /cart]"
    assert html =~ ~s(name="quantity[#{cake.id}]" value="2")
    assert html =~ ~s(<input type="hidden" name="next" value="pay">)

    conn = conn |> again() |> post("/cart", %{"next" => "pay", "delivery" => "pickup"})
    assert redirected_to(conn) =~ "/dev/shop-checkout/"
    order = Repo.one!(Order)
    customer = %{"name" => "Ann Secret"}
    Orders.settle(order, %{status: :paid, payment_id: "pi_1", customer: customer})

    html = site |> visitor() |> get("/orders/#{order.token}") |> html_response(200)
    assert html =~ "<dl>paid €10</dl>"
    refute html =~ "Ann Secret"
  end

  test "takes a booking", context do
    site = own_site(context)
    {:ok, _} = Modules.gift(site, "bookings", 1)
    hours = Map.new(1..7, &{to_string(&1), "9:00-10:00"})
    settings = %{"email" => "a@b.test", "hours" => hours, "notice_hours" => 0}
    {:ok, _} = Bookings.update_settings(site, settings)
    attrs = %{"name" => "Haircut", "minutes" => 60, "service_options" => %{"fee" => "€35"}}
    {:ok, service} = Bookings.create_service(site, attrs)

    assert site |> visitor() |> get("/book") |> html_response(200) =~ "<dt>Haircut €35</dt>"

    html = site |> visitor() |> get("/book/#{service.id}") |> html_response(200)
    [_, day, url] = Regex.run(~r/<var>(\w\w) (.*?)<\/var>.*$/, html)
    assert day in ~w(ma di wo do vr za zo)
    html = site |> visitor() |> get(url) |> html_response(200)
    assert html =~ ~s(<form method="post" action="/book/#{service.id}">)
    assert html =~ ~s(title="Naam")

    shown = System.system_time(:second) - 60
    id = {{"booking", service.id}, shown}
    token = Phoenix.Token.sign(MastheadWeb.Endpoint, "module-form", id)
    [_, at] = String.split(url, "at=")
    who = %{"at" => at, "token" => token, "name" => "Ann Secret", "email" => "ann@example.com"}

    page = "/book/#{service.id}"
    html = site |> visitor() |> post(page, %{who | "name" => ""}) |> html_response(422)
    assert html =~ "<em>Please check the marked fields.</em>"

    path = site |> visitor() |> post(page, who) |> redirected_to()
    html = site |> visitor() |> get(path) |> html_response(200)
    assert html =~ "<dl>booked 09:00</dl>"
    assert html =~ ~s(<form method="post" action="#{path}/cancel">)
    refute html =~ "Ann Secret"
  end

  # ---- a theme and a module that don't go together ----

  test "a module can't be added, bought or gifted", %{site: site} = context do
    {:ok, site} = use_theme(site, plain_theme(context))

    for result <- [
          Modules.add_free(site, "forms"),
          Modules.gift(site, "ecommerce", 1),
          Billing.buy(site, "ecommerce", "monthly", "https://back")
        ] do
      assert {:error, "The theme Plain" <> rest} = result
      assert rest =~ "doesn't support"
    end

    {:ok, view, html} = live(context.conn, "/#{site.slug}/modules")
    assert html =~ "doesn&#39;t support this"
    assert has_element?(view, ~s(a[href="/#{site.slug}/theme?module=forms"]))
    refute Modules.on?(site, "forms")
  end

  test "such a theme can't be chosen while the module is on", %{site: site} = context do
    theme = plain_theme(context)
    {:ok, _} = Modules.add_free(site, "forms")
    {:ok, _} = Themes.install_theme(site, theme)

    assert {:error, changeset} = Sites.update_settings(site, %{"theme_id" => theme.id})
    assert {"The theme Plain" <> _, _} = changeset.errors[:theme_id]

    assert {:error, "The theme Plain" <> _} =
             Tools.call(site, context.user, "use_theme", %{"theme" => theme.slug})

    {:ok, view, _html} = live(context.conn, "/#{site.slug}/theme")
    assert has_element?(view, ".is-blocked", "Doesn't support Forms")
    assert has_element?(view, "input[value='#{theme.id}'][disabled]")

    {:ok, view, _html} = live(context.conn, "/#{site.slug}/theme?module=forms")
    refute has_element?(view, "input[value='#{theme.id}']")

    Modules.remove_free(site, "forms")
    assert {:ok, _} = Sites.update_settings(site, %{"theme_id" => theme.id})
  end

  test "an update that drops a module in use is refused", %{user: user, n: n} = context do
    site = own_site(context)

    without = %{
      "version" => "1.1.0",
      "modules" => ["products", "ecommerce", "bookings"],
      "page_options" => [],
      "form_options" => []
    }

    fewer = own_manifest(n, without)

    {:ok, _} = Modules.add_free(site, "forms")
    assert {:error, {:modules_in_use, 1} = reason} = install(user, fewer, @own)
    assert Package.format_error(reason) =~ "supports fewer modules"

    Modules.remove_free(site, "forms")
    assert {:ok, %{version: "1.1.0"}} = install(user, fewer, @own)
  end

  test "a theme has the templates of the modules it lists", %{user: user, n: n} do
    assert {:error, reason} =
             install(user, own_manifest(n), Map.delete(@own, "templates/cart.liquid"))

    assert Package.format_error(reason) =~ "cart"
  end

  test "themes are found by the modules they support", %{user: user, site: site} = context do
    plain = plain_theme(context)
    {:ok, own} = install(user, own_manifest(context.n), @own)

    {:ok, view, _html} = live(context.conn, "/marketplace/my-themes?module=ecommerce")

    assert has_element?(
             view,
             "#theme-card-#{own.id}",
             "Works with Forms, Products, Ecommerce and Bookings"
           )

    refute has_element?(view, "#theme-card-#{plain.id}")
    view |> element("#module-filter") |> render_change(%{"module" => ""})
    assert has_element?(view, "#theme-card-#{plain.id}")

    list = &Tools.call(site, user, "list_themes", Map.put(&1, "from", "mine"))
    assert {:ok, [_, _]} = list.(%{})
    assert {:ok, [%{slug: slug, modules: [_, _, _, _]}]} = list.(%{"module" => "forms"})
    assert slug == own.slug
  end

  # ---- editing ----

  test "a theme's extras are filled in with the product and the form", context do
    site = own_site(context)
    {:ok, _} = Licenses.gift(site, 1)
    {:ok, _} = Modules.gift(site, "products", 1)
    {:ok, _} = Modules.add_free(site, "forms")

    {:ok, cake} =
      Products.create_product(site, %{"name" => "Cake", "product_options" => %{"other" => "x"}})

    {:ok, view, _html} = live(context.conn, "/#{site.slug}/products/#{cake.id}/edit")
    view |> form("form.form", product: %{product_options: %{color: "red"}}) |> render_submit()
    assert Repo.reload!(cake).product_options == %{"color" => "red", "other" => "x"}

    form = contact(site)
    {:ok, view, _html} = live(context.conn, "/#{site.slug}/forms/#{form.id}/edit")
    view |> form("form.form", form: %{form_options: %{note: "Hi"}}) |> render_submit()
    assert Repo.reload!(form).form_options == %{"note" => "Hi"}
  end

  test "the CLI sets fields and extras", %{user: user} = context do
    site = own_site(context)
    {:ok, _} = Modules.gift(site, "products", 1)
    call = &Tools.call(site, user, &1, &2)
    cake = %{"name" => "Cake", "product_options" => %{"color" => "red"}}
    assert {:ok, %{product_options: %{"color" => "red"}}} = call.("create_product", cake)

    assert {:error, "product_options: " <> _} =
             call.("update_product", %{"product" => "cake", "product_options" => %{"size" => 1}})

    assert {:ok, %{token_values: %{"pick" => id}}} =
             call.("set_theme_tokens", %{"tokens" => %{"pick" => "cake"}})

    assert Products.get_product!(site.id, id).slug == "cake"

    blocks = %{"blocks" => [%{"form" => "contact"}]}

    assert {:error, message} = call.("create_page", %{"title" => "A", "page_options" => blocks})
    assert message =~ "needs the module forms"
  end

  # ---- older themes ----

  test "a v1 theme has none of this", %{user: user, n: n, site: site} do
    template = "{% if modules %}yes{% endif %}{% if cart %}yes{% endif %}{{ body_html }}"
    {:ok, theme} = install(user, plain_manifest(n), %{"templates/page.liquid" => template})
    {:ok, site} = use_theme(site, theme)
    page(site, %{})
    html = site |> visitor() |> get("/about") |> html_response(200)
    assert html =~ "[form:x]"
    refute html =~ "yes"

    tag = %{"templates/page.liquid" => "{% form page %}{% endform %}"}
    manifest = %{plain_manifest(n) | "slug" => "tag#{n}"}
    assert {:error, _reason} = install(user, manifest, tag)
  end
end
