defmodule Masthead.Themes.ModulePresenter do
  @moduledoc """
  What modules look like to a v2 theme: forms, products, the cart, orders and appointments
  as plain maps.
  Like `Masthead.Themes.Presenter`, this is the only way they reach a template.

  Two things are kept out of templates: what a customer told the site, and what is only the
  owner's business, such as how many people wrote. What a visitor just typed does come
  along, escaped (see `Masthead.Themes.Filters.V2`).

  `wrappers` in these maps is for `Masthead.Themes.ModuleTag`: what can be sent, where to,
  and with which hidden inputs. Its key is an atom, so templates can't reach it.
  """
  alias Masthead.{Bookings, Content, Forms, Modules, Products, Shop}
  alias Masthead.Bookings.Service
  alias Masthead.Forms.Field
  alias Masthead.Products.Product
  alias Masthead.Shop.Cart
  alias Masthead.Themes.{FieldResolver, Manifest, Messages, RenderCache}

  # A product can point at others in its options, and those at others again.
  @max_depth 2

  @doc """
  What everything here needs to know: the site, the theme's manifest, its tokens (for the
  texts) and the visitor's cart.
  """
  def context(site, manifest, tokens, cart),
    do: %{site: site, manifest: manifest, tokens: tokens, cart: cart || %{}, depth: 0}

  # ---- on every page ----

  @doc "The modules the site has and the theme shows, with where they are."
  def modules(context) do
    %{
      "forms" => if(shown?(context, "forms"), do: %{}),
      "products" => if(shown?(context, "products"), do: products_module(context)),
      "ecommerce" => if(shown?(context, "ecommerce"), do: %{"open" => open?(context)}),
      "bookings" => if(shown?(context, "bookings"), do: bookings_module(context))
    }
  end

  defp bookings_module(context) do
    open? = bookable?(context)

    %{
      "url" => "/book",
      "open" => open?,
      "own_page" => own_page?(context, "book"),
      "services" => if(open?, do: Enum.map(services(context), &service(&1, context)), else: [])
    }
  end

  defp products_module(context) do
    %{
      "url" => "/products",
      "any" => all_products(context) != [],
      "own_page" => own_page?(context, "products")
    }
  end

  defp own_page?(%{site: site}, slug),
    do: Content.get_published_page_by_slug(site.id, slug) != nil

  @doc "How full the cart is, or nil without a shop."
  def cart_summary(context) do
    if shown?(context, "ecommerce"),
      do: %{"count" => Cart.count(context.cart), "url" => "/cart"}
  end

  defp shown?(context, key), do: key in context.manifest.modules and key in on(context.site)

  defp on(site),
    do: RenderCache.fetch(:modules_on, fn -> Enum.map(Modules.list_on(site), & &1.key) end)

  defp open?(%{site: site} = context),
    do: shown?(context, "ecommerce") and RenderCache.fetch(:shop_open, fn -> Shop.open?(site) end)

  defp bookable?(%{site: site} = context) do
    shown?(context, "bookings") and
      RenderCache.fetch(:bookings_open, fn -> Bookings.open?(site) end)
  end

  # ---- what an owner picked in a field ----

  @doc "What the stored value of a field of `type` stands for, or nil."
  def chosen(_type, value, _context) when value in [nil, ""], do: nil
  def chosen(_type, _value, %{depth: depth}) when depth >= @max_depth, do: nil

  def chosen("form", value, context) do
    form = if shown?(context, "forms"), do: find_form(context.site, FieldResolver.id(value))
    if form, do: form(form, context)
  end

  def chosen("product", value, context) do
    id = FieldResolver.id(value)
    product = context |> all_products() |> Enum.find(&(&1.id == id))
    if product, do: product(product, context)
  end

  def chosen("products", value, context) do
    if shown?(context, "products"),
      do: context |> all_products() |> in_category(value) |> Enum.map(&product(&1, context))
  end

  def chosen("service", value, context) do
    id = FieldResolver.id(value)
    service = if bookable?(context), do: context |> services() |> Enum.find(&(&1.id == id))
    if service, do: service(service, context)
  end

  defp find_form(_site, nil), do: nil

  defp find_form(site, id),
    do: RenderCache.fetch({:form, id}, fn -> Forms.get_form(site.id, id) end)

  defp in_category(products, "category:" <> category),
    do: Enum.filter(products, &(String.downcase(&1.category) == String.downcase(category)))

  defp in_category(products, _all), do: products

  # The options a theme gives each form or product, one step further from the page.
  defp options(stored, fields, context) do
    fields
    |> Manifest.merge_fields(stored || %{})
    |> FieldResolver.resolve(fields, %{context | depth: context.depth + 1})
  end

  # ---- forms ----

  @doc """
  A form. `sent` is what came of sending it: `values` and `errors` by the field's name, a
  `problem`, what it is `about`, and whether it was `sent?`.
  """
  def form(form, context, sent \\ %{}) do
    about = sent[:about]

    %{
      "name" => form.name,
      "slug" => form.slug,
      "url" => "/forms/" <> form.slug,
      "intro" => form.intro,
      "button_label" => form.button_label,
      "success_message" => form.success_message,
      "sent" => sent[:sent?] || false,
      "error" => Messages.text(context.tokens, sent[:problem]),
      "about" => typed(about),
      "options" => options(form.form_options, context.manifest.form_options, context),
      "fields" => fields(form, context, sent),
      wrappers: %{
        "form" => %{
          action: "/forms/" <> form.slug,
          hidden: %{"token" => Forms.token(form), "about" => about},
          trap: true
        }
      }
    }
  end

  defp fields(form, context, sent) do
    for {field, index} <- Enum.with_index(form.fields) do
      name = "f#{index}"
      value = sent[:values][name] || ""
      error = sent[:errors][name]

      %{
        "id" => "#{form.slug}-#{name}",
        "name" => name,
        "label" => field.label,
        "type" => field.type,
        "required" => field.required,
        "value" => if(field.type == "checkbox", do: "Yes", else: typed(value)),
        "checked" => field.type == "checkbox" and value == "Yes",
        "choices" => choices(field, value),
        "error" => Messages.text(context.tokens, error)
      }
    end
  end

  defp choices(%Field{type: "select"} = field, chosen),
    do:
      for(
        choice <- Field.choices(field),
        do: %{"value" => choice, "selected" => choice == chosen}
      )

  defp choices(_field, _chosen), do: []

  defp typed(nil), do: nil
  defp typed(text), do: Solid.HTML.html_escape(text)

  # ---- products ----

  @doc "A product, as in a list and on its own page."
  def product(%Product{} = product, context) do
    images = Map.get(images(context), product.id, [])
    buyable? = buyable?(product, context)

    %{
      "name" => product.name,
      "slug" => product.slug,
      "url" => "/products/" <> product.slug,
      "summary" => product.summary,
      "description" => Content.render_body(product.description, "markdown"),
      "category" => product.category,
      "category_url" => category_url(product.category),
      "image" => List.first(images),
      "images" => images,
      "price" => price(product.price_cents, context),
      "sold_out" => Product.sold_out?(product),
      "stock" => product.stock,
      "buyable" => buyable?,
      "max_quantity" => min(product.stock || Cart.max_quantity(), Cart.max_quantity()),
      "options" => options(product.product_options, context.manifest.product_options, context),
      wrappers: if(buyable?, do: %{"add_to_cart" => add_to_cart(product)}, else: %{})
    }
  end

  defp add_to_cart(product), do: %{action: "/cart/add", hidden: %{"product" => product.slug}}

  defp buyable?(product, context),
    do: not Product.sold_out?(product) and (product.price_cents || 0) > 0 and open?(context)

  defp category_url(""), do: nil
  defp category_url(category), do: "/products?" <> URI.encode_query(category: category)

  defp price(cents, context), do: Products.format_price(cents, currency(context.site))

  defp currency(site),
    do: RenderCache.fetch(:currency, fn -> Products.settings(site)["currency"] end)

  # Read at once: a page that shows one product often shows them all.
  defp all_products(%{site: site} = context) do
    if shown?(context, "products"),
      do: RenderCache.fetch(:products, fn -> Products.list_published(site.id) end),
      else: []
  end

  defp images(%{site: site} = context),
    do: RenderCache.fetch(:images, fn -> Products.image_urls(site.id, all_products(context)) end)

  # ---- the pages of modules ----

  @doc """
  The page a module's template is shown on, and the variables that template gets, for one of
  `{:form, form, sent}`, `{:products, category}`, `{:product, product}`,
  `{:cart, lines, problem}`, `{:order, order, processing?}`, `:services`,
  `{:times, service, times}`, `{:booking_form, service, at, sent}` and `{:booking, booking}`.
  """
  def page({:form, form, sent}, context) do
    shown = form(form, context, sent)
    {"form", form.name, shown["url"], %{"form" => shown}}
  end

  def page({:products, category}, context) do
    products = all_products(context)
    categories = Products.categories(products)
    current = Enum.find(categories, &(&1 == category))
    listed = if current, do: in_category(products, "category:" <> current), else: products

    {"products", Messages.text(context.tokens, "products_title"), "/products",
     %{
       "products" => Enum.map(listed, &product(&1, context)),
       "categories" => Enum.map(categories, &category(&1, current)),
       "current_category" => current
     }}
  end

  def page({:product, product}, context) do
    shown = product(product, context)
    {"product", product.name, shown["url"], %{"product" => shown}}
  end

  def page({:cart, lines, problem}, context) do
    {"cart", Messages.text(context.tokens, "cart_title"), "/cart",
     %{"cart" => cart(lines, problem, context)}}
  end

  def page({:order, order, processing?}, context) do
    title = Messages.text(context.tokens, {"order_title", %{count: order.number}})
    shown = order(order, processing?, context)
    {"order", title, shown["url"], %{"order" => shown}}
  end

  def page(:services, context) do
    {"services", booking_text(context, "services_title"), "/book",
     %{"services" => Enum.map(services(context), &service(&1, context))}}
  end

  # `times` has the free ones by day, where the visitor can look further, and a `problem`.
  def page({:times, service, times}, context) do
    shown = service(service, context)
    look = &if(&1, do: "#{shown["url"]}?from=#{&1}")

    {"times", service.name, shown["url"],
     %{
       "service" => shown,
       "days" => Enum.map(times.days, &day(&1, shown["url"], context)),
       "earlier" => look.(times.earlier),
       "later" => look.(times.later),
       "timezone" => Bookings.settings(context.site)["timezone"],
       "error" => booking_text(context, times[:problem])
     }}
  end

  def page({:booking_form, service, at, sent}, context) do
    shown = service(service, context)

    {"booking_form", service.name, shown["url"],
     %{"booking" => new_booking(shown, at, sent, context)}}
  end

  def page({:booking, booking}, context) do
    shown = booking(booking, context)
    {"booking", booking_text(context, "booking_title"), shown["url"], %{"booking" => shown}}
  end

  defp category(name, current),
    do: %{"name" => name, "url" => category_url(name), "active" => name == current}

  # ---- the shop ----

  defp cart(lines, problem, context) do
    settings = Shop.settings(context.site)
    open? = open?(context)
    change = %{action: "/cart", hidden: %{}}
    order = %{action: "/cart", hidden: %{"next" => "pay"}}
    orderable = if open? and lines != [], do: %{"checkout" => order}, else: %{}

    context
    |> cart_summary()
    |> Map.merge(%{
      "lines" => Enum.map(lines, &line(&1, context)),
      "total" => price(Cart.total(lines), context),
      "error" => Messages.text(context.tokens, problem),
      "open" => open?,
      "deliveries" => settings |> Shop.deliveries() |> deliveries(settings, context),
      "terms" => terms(context.site, settings["terms_page"]),
      wrappers: Map.put(orderable, "update_cart", change)
    })
  end

  defp line(line, context) do
    id = to_string(line.product.id)

    %{
      "id" => id,
      "product" => product(line.product, context),
      "quantity" => line.quantity,
      "quantity_name" => "quantity[#{id}]",
      "max_quantity" => Cart.max_quantity(),
      "price" => price(line.cents, context),
      "error" => Messages.text(context.tokens, line.problem)
    }
  end

  defp deliveries(names, settings, context) do
    for name <- names, do: delivery(name, settings, context, name == hd(names))
  end

  # Without a price it is free.
  defp delivery(name, settings, context, first?) do
    cents = Shop.shipping_cents(settings, name)
    shipping? = name == "shipping"

    %{
      "value" => name,
      "price" => if(cents > 0, do: price(cents, context)),
      "info" => if(shipping?, do: "", else: settings["pickup_info"]),
      "countries" =>
        if(shipping?, do: Enum.map(settings["countries"], &Shop.country_name/1), else: []),
      "selected" => first?
    }
  end

  defp terms(_site, nil), do: nil

  defp terms(site, slug) do
    page = Content.get_published_page_by_slug(site.id, slug)
    if page, do: %{"title" => page.title, "url" => "/" <> page.slug}
  end

  # Whoever has the address of this page sees it, so it says nothing about the customer.
  defp order(order, processing?, context) do
    settings = Shop.settings(context.site)
    amount = &Products.format_price(&1, order.currency)

    %{
      "number" => order.number,
      "url" => "/orders/" <> order.token,
      "status" => if(processing?, do: "processing", else: order.status),
      "delivery" => order.delivery,
      "lines" => Enum.map(order.items, &item(&1, amount)),
      "shipping" => if(order.delivery == "shipping", do: amount.(order.shipping_cents)),
      "total" => amount.(order.total_cents),
      "pickup_info" => if(order.delivery == "pickup", do: settings["pickup_info"], else: ""),
      "email" => settings["email"]
    }
  end

  defp item(item, amount) do
    %{
      "name" => item["name"],
      "quantity" => item["quantity"],
      "price" => amount.(item["quantity"] * item["price_cents"])
    }
  end

  # ---- bookings ----

  defp services(%{site: site}),
    do: RenderCache.fetch(:services, fn -> Bookings.list_services(site.id) end)

  @doc "Something that can be booked."
  def service(%Service{} = service, context) do
    %{
      "id" => service.id,
      "name" => service.name,
      "description" => service.description,
      "minutes" => service.minutes,
      "url" => "/book/#{service.id}",
      "options" => options(service.service_options, context.manifest.service_options, context)
    }
  end

  defp day({date, times}, url, context) do
    date
    |> date(context)
    |> Map.put("times", for(time <- times, do: %{"time" => clock(time), "url" => at(url, time)}))
  end

  defp at(url, time), do: "#{url}?at=#{NaiveDateTime.to_iso8601(time)}"
  defp clock(time), do: Calendar.strftime(time, "%H:%M")

  # In parts, because every language puts them in another order.
  defp date(date, context) do
    %{
      "date" => Date.to_iso8601(date),
      "weekday" => name_in(context, "weekdays", Date.day_of_week(date)),
      "day" => date.day,
      "month" => name_in(context, "months", date.month),
      "year" => date.year
    }
  end

  defp moment(at, context),
    do: at |> NaiveDateTime.to_date() |> date(context) |> Map.put("time", clock(at))

  defp name_in(context, list, number) do
    names = context |> booking_text(list) |> String.split(",")
    names |> Enum.at(number - 1, "") |> String.trim()
  end

  # `sent` is as with `form/3`.
  defp new_booking(service, at, sent, context) do
    hidden = %{
      "at" => NaiveDateTime.to_iso8601(at),
      "token" => Forms.token(%{id: {"booking", service["id"]}})
    }

    %{
      "service" => service,
      "at" => moment(at, context),
      "change_url" => "#{service["url"]}?from=#{NaiveDateTime.to_date(at)}",
      "fields" => Enum.map(Bookings.fields(), &booking_field(&1, sent, context)),
      "error" => booking_text(context, sent[:problem]),
      wrappers: %{"book" => %{action: service["url"], hidden: hidden, trap: true}}
    }
  end

  defp booking_field(%{name: name} = field, sent, context) do
    %{
      "id" => "booking-" <> name,
      "name" => name,
      "label" => booking_text(context, field.label),
      "type" => field.type,
      "required" => field.required,
      "value" => typed(sent[:values][name] || ""),
      "error" => booking_text(context, sent[:errors][name])
    }
  end

  # Whoever has the address of this page sees it, so it doesn't say who the customer is.
  defp booking(booking, context) do
    url = "/bookings/" <> booking.token
    upcoming? = Bookings.upcoming?(booking)
    cancel = %{"cancel_booking" => %{action: url <> "/cancel", hidden: %{}}}

    %{
      "service_name" => booking.service_name,
      "at" => moment(booking.local_start, context),
      "minutes" => DateTime.diff(booking.ends_at, booking.starts_at, :minute),
      "status" => booking_status(booking, upcoming?),
      "url" => url,
      "calendar_url" => if(upcoming?, do: url <> "/calendar"),
      "email" => Bookings.settings(context.site)["email"],
      wrappers: if(upcoming?, do: cancel, else: %{})
    }
  end

  defp booking_status(%{status: "canceled"}, _upcoming?), do: "canceled"
  defp booking_status(_booking, true), do: "booked"
  defp booking_status(_booking, false), do: "over"

  defp booking_text(context, message), do: Messages.text(context.tokens, message, "booking_texts")
end
