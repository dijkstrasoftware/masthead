defmodule MastheadWeb.ModuleHTML do
  @moduledoc """
  What modules look like on the public site: plain HTML that goes inside the
  theme's own `page` template, so it works in every theme.

  Fonts and colors are inherited. The styles use `:where()`, which has no
  specificity, so any rule in a theme wins from them.
  """
  use Phoenix.Component

  alias Masthead.Forms.Field
  alias Masthead.Products
  alias Masthead.Products.Product
  alias Masthead.Shop
  alias Masthead.Shop.Cart

  @css """
  :where(.mh-form){display:grid;gap:1.1em;max-width:36em;margin:1.5em 0}
  :where(.mh-form *,.mh-products *,.mh-product *){box-sizing:border-box}
  :where(.mh-field){display:grid;gap:.35em}
  :where(.mh-field label){font-weight:600}
  :where(.mh-field-check){display:flex;gap:.6em;align-items:baseline}
  :where(.mh-form input:not([type=checkbox]),.mh-form select,.mh-form textarea){width:100%;font:inherit;color:inherit;background:transparent;padding:.6em .75em;border:1px solid color-mix(in srgb,currentColor 35%,transparent);border-radius:.4em}
  :where(.mh-form textarea){min-height:8em;resize:vertical}
  :where(.mh-error){margin:0;font-size:.9em;color:#b42318}
  :where(.mh-note){padding:.9em 1.1em;border:1px solid color-mix(in srgb,currentColor 25%,transparent);border-radius:.4em}
  :where(.mh-button){display:inline-block;justify-self:start;font:inherit;font-weight:600;line-height:1.3;padding:.7em 1.4em;border:0;border-radius:.4em;cursor:pointer;text-decoration:none;background:var(--accent,#1f2937);color:#fff}
  a.mh-button,a.mh-button:hover{color:#fff;text-decoration:none}
  .mh-hidden{position:absolute!important;left:-9999px!important}
  :where(.mh-products){display:grid;grid-template-columns:repeat(auto-fill,minmax(min(100%,14em),1fr));gap:1.75em;margin:1.5em 0;padding:0;list-style:none}
  :where(.mh-products li){margin:0;padding:0}
  :where(.mh-card){display:block;color:inherit;text-decoration:none}
  :where(.mh-card img,.mh-noimage){display:block;width:100%;aspect-ratio:4/3;object-fit:cover;border-radius:.5em;margin:0 0 .7em;background:color-mix(in srgb,currentColor 8%,transparent)}
  :where(.mh-card strong,.mh-card span){display:block}
  :where(.mh-summary,.mh-soldout){font-size:.92em;opacity:.75}
  :where(.mh-price){font-weight:600}
  :where(.mh-filters){display:flex;flex-wrap:wrap;gap:.5em 1.1em;margin:1em 0}
  :where(.mh-filters [aria-current]){font-weight:700;text-decoration:none}
  :where(.mh-photos){display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,16em),1fr));gap:1em;margin:1.5em 0}
  :where(.mh-photos img){display:block;width:100%;height:auto;border-radius:.5em;margin:0}
  :where(.mh-product .mh-price){font-size:1.3em}
  :where(.mh-shop *){box-sizing:border-box}
  :where(.mh-buy){display:flex;flex-wrap:wrap;gap:.75em;align-items:center;margin:1.5em 0}
  :where(.mh-quantity){font:inherit;color:inherit;background:transparent;width:4.5em;padding:.6em .5em .6em .75em;border:1px solid color-mix(in srgb,currentColor 35%,transparent);border-radius:.4em}
  :where(.mh-cart-link){text-align:right;margin:0}
  :where(.mh-lines){list-style:none;margin:1.5em 0 0;padding:0}
  :where(.mh-lines li){display:grid;grid-template-columns:1fr auto;gap:.25em 1em;align-items:center;margin:0;padding:1em 0;border-top:1px solid color-mix(in srgb,currentColor 18%,transparent)}
  :where(.mh-lines .mh-item){display:flex;gap:.9em;align-items:center;min-width:0;overflow-wrap:anywhere}
  :where(.mh-lines img){width:3.5em;height:3.5em;flex:none;object-fit:cover;border-radius:.4em;margin:0}
  :where(.mh-item-change){display:flex;gap:.9em;align-items:center}
  :where(.mh-plain-button){font:inherit;color:inherit;background:none;border:0;padding:.4em 0;text-decoration:underline;cursor:pointer}
  :where(.mh-total){font-weight:700}
  :where(.mh-day){font-size:1.1em;margin:1.4em 0 .5em}
  :where(.mh-slots){display:flex;flex-wrap:wrap;gap:.5em;margin:0}
  :where(.mh-slot){padding:.45em .8em;border:1px solid color-mix(in srgb,currentColor 35%,transparent);border-radius:.4em;text-decoration:none;font-variant-numeric:tabular-nums}
  :where(.mh-delivery){display:grid;gap:.5em;margin:1.5em 0;padding:0;border:0}
  :where(.mh-delivery legend){font-weight:600;margin-bottom:.4em;padding:0}
  :where(.mh-delivery label){display:flex;gap:.6em;align-items:baseline}
  """

  @doc "A component as a string, to put in a page's body."
  def to_html(rendered), do: rendered |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()

  # Theme pages have no head to put this in.
  def styles(assigns) do
    assigns = assign(assigns, :css, String.replace(@css, "\n", ""))

    ~H"""
    <style phx-no-curly-interpolation>
      <%= Phoenix.HTML.raw(@css) %>
    </style>
    """
  end

  attr :form, :map, required: true
  attr :token, :string, required: true
  attr :values, :map, default: %{}
  attr :errors, :map, default: %{}
  attr :problem, :string, default: nil
  attr :about, :string, default: nil

  def form(assigns) do
    ~H"""
    <.styles />
    <form class="mh-form" id={"form-" <> @form.slug} method="post" action={"/forms/" <> @form.slug}>
      <p :if={@form.intro != ""} class="mh-intro">{@form.intro}</p>
      <p :if={@problem} class="mh-note mh-error" role="alert">{@problem}</p>
      <p :if={@about} class="mh-about">About: <strong>{@about}</strong></p>
      <input type="hidden" name="about" value={@about} />
      <input type="hidden" name="token" value={@token} />
      <div class="mh-hidden" aria-hidden="true">
        <label>
          Leave this empty <input type="text" name="website" tabindex="-1" autocomplete="off" />
        </label>
      </div>
      <.field
        :for={{field, index} <- Enum.with_index(@form.fields)}
        field={field}
        name={"f#{index}"}
        id={"#{@form.slug}-f#{index}"}
        value={@values["f#{index}"] || ""}
        error={@errors["f#{index}"]}
      />
      <button type="submit" class="mh-button">{@form.button_label}</button>
    </form>
    """
  end

  defp field(%{field: %Field{type: "checkbox"}} = assigns) do
    ~H"""
    <div class="mh-field">
      <div class="mh-field-check">
        <input
          type="checkbox"
          id={@id}
          name={@name}
          value="Yes"
          checked={@value == "Yes"}
          required={@field.required}
        />
        <label for={@id}>{@field.label}</label>
      </div>
      <p :if={@error} class="mh-error">{@error}</p>
    </div>
    """
  end

  defp field(assigns) do
    ~H"""
    <div class="mh-field">
      <label for={@id}>
        {@field.label}<span :if={@field.required} aria-hidden="true"> *</span>
      </label>
      <.control field={@field} name={@name} id={@id} value={@value} />
      <p :if={@error} class="mh-error">{@error}</p>
    </div>
    """
  end

  defp control(%{field: %Field{type: "textarea"}} = assigns) do
    ~H"""
    <textarea id={@id} name={@name} maxlength="5000" required={@field.required} phx-no-format>{"\n" <> @value}</textarea>
    """
  end

  defp control(%{field: %Field{type: "select"}} = assigns) do
    ~H"""
    <select id={@id} name={@name} required={@field.required}>
      <option value="">Choose…</option>
      <option :for={choice <- Field.choices(@field)} value={choice} selected={choice == @value}>
        {choice}
      </option>
    </select>
    """
  end

  defp control(assigns) do
    ~H"""
    <input
      type={@field.type}
      id={@id}
      name={@name}
      value={@value}
      maxlength={@field.type not in ~w(date number) && "5000"}
      step={@field.type == "number" && "any"}
      autocomplete={@field.type in ~w(email tel) && @field.type}
      required={@field.required}
    />
    """
  end

  attr :message, :string, required: true

  def sent(assigns) do
    ~H"""
    <.styles />
    <p class="mh-note" role="status">{@message}</p>
    <p><a href="/">Back to the homepage</a></p>
    """
  end

  attr :products, :list, required: true
  attr :images, :map, required: true
  attr :currency, :string, required: true

  def products(assigns) do
    ~H"""
    <.styles />
    <ul class="mh-products">
      <li :for={product <- @products}>
        <a class="mh-card" href={"/products/" <> product.slug}>
          <img :if={@images[product.id] != []} src={hd(@images[product.id])} alt="" loading="lazy" />
          <span :if={@images[product.id] == []} class="mh-noimage"></span>
          <strong>{product.name}</strong>
          <span :if={product.price_cents} class="mh-price">
            {Products.format_price(product.price_cents, @currency)}
          </span>
          <span :if={product.summary != ""} class="mh-summary">{product.summary}</span>
          <span :if={Product.sold_out?(product)} class="mh-soldout">Sold out</span>
        </a>
      </li>
    </ul>
    <p :if={@products == []}>Nothing here yet.</p>
    """
  end

  attr :categories, :list, required: true
  attr :current, :string, default: nil

  def filters(assigns) do
    ~H"""
    <nav :if={@categories != []} class="mh-filters" aria-label="Categories">
      <a href="/products" aria-current={is_nil(@current) && "page"}>All</a>
      <a
        :for={category <- @categories}
        href={"/products?" <> URI.encode_query(category: category)}
        aria-current={category == @current && "page"}
      >
        {category}
      </a>
    </nav>
    """
  end

  attr :product, :map, required: true
  attr :images, :list, required: true
  attr :price, :string, default: nil
  attr :description, :string, required: true
  attr :buyable?, :boolean, default: false
  attr :order_path, :string, default: nil

  def product(assigns) do
    ~H"""
    <.styles />
    <div class="mh-product">
      <div :if={@images != []} class="mh-photos">
        <img :for={url <- @images} src={url} alt={@product.name} />
      </div>
      <p :if={@price} class="mh-price">{@price}</p>
      <p :if={@product.summary != ""}>{@product.summary}</p>
      {Phoenix.HTML.raw(@description)}
      <p :if={Product.sold_out?(@product)} class="mh-soldout"><strong>Sold out</strong></p>
      <form :if={@buyable?} class="mh-buy" method="post" action="/shop/cart/add">
        <input type="hidden" name="product" value={@product.slug} />
        <input
          type="number"
          name="quantity"
          value="1"
          min="1"
          max={min(@product.stock || Cart.max_quantity(), Cart.max_quantity())}
          class="mh-quantity"
          aria-label="Quantity"
          required
        />
        <button type="submit" class="mh-button">Add to cart</button>
      </form>
      <p :if={not Product.sold_out?(@product) and @order_path != nil}>
        <a class="mh-button" href={@order_path}>Order</a>
      </p>
      <p><a href="/products">All products</a></p>
    </div>
    """
  end

  # ---- the shop ----

  attr :count, :integer, required: true

  def cart_link(assigns) do
    ~H"""
    <p class="mh-cart-link"><a href="/shop/cart">Cart ({@count})</a></p>
    """
  end

  attr :lines, :list, required: true
  attr :images, :map, required: true
  attr :currency, :string, required: true
  attr :deliveries, :list, required: true
  attr :settings, :map, required: true
  attr :terms, :map, default: nil
  attr :open?, :boolean, required: true
  attr :problem, :string, default: nil

  def cart(%{lines: []} = assigns) do
    ~H"""
    <.styles />
    <div class="mh-shop">
      <p :if={@problem} class="mh-note mh-error" role="alert">{@problem}</p>
      <p>Your cart is empty.</p>
      <p><a href="/products">See the products</a></p>
    </div>
    """
  end

  def cart(assigns) do
    ~H"""
    <.styles />
    <form class="mh-shop mh-cart" method="post" action="/shop/cart">
      <p :if={@problem} class="mh-note mh-error" role="alert">{@problem}</p>
      <ul class="mh-lines">
        <li :for={line <- @lines}>
          <span class="mh-item">
            <img :if={@images[line.product.id] != []} src={hd(@images[line.product.id])} alt="" />
            <span>
              <a href={"/products/" <> line.product.slug}>{line.product.name}</a>
              <span :if={line.problem} class="mh-error">{line.problem}</span>
            </span>
          </span>
          <span class="mh-price">{Products.format_price(line.cents, @currency)}</span>
          <span class="mh-item-change">
            <input
              type="number"
              name={"quantity[#{line.product.id}]"}
              value={line.quantity}
              min="0"
              max={Cart.max_quantity()}
              class="mh-quantity"
              aria-label={"Quantity of " <> line.product.name}
              required
            />
            <%!-- The first button is the one that Enter presses. --%>
            <button type="submit" class="mh-plain-button">Update</button>
            <button type="submit" name="remove" value={line.product.id} class="mh-plain-button">
              Remove
            </button>
          </span>
        </li>
        <li class="mh-total">
          <span>Total{if "shipping" in @deliveries, do: ", without shipping"}</span>
          <span>{Products.format_price(Cart.total(@lines), @currency)}</span>
        </li>
      </ul>
      <fieldset :if={@open?} class="mh-delivery">
        <legend>How do you want to receive it?</legend>
        <label :for={{delivery, index} <- Enum.with_index(@deliveries)}>
          <input type="radio" name="delivery" value={delivery} checked={index == 0} required />
          <span>{delivery_label(delivery, @settings, @currency)}</span>
        </label>
      </fieldset>
      <p :if={@open? and @terms != nil} class="mh-summary">
        By ordering you accept <a href={"/" <> @terms.slug}>{@terms.title}</a>.
      </p>
      <%!-- EU law wants a button that says that ordering means paying. --%>
      <button :if={@open?} type="submit" name="next" value="pay" class="mh-button">
        Order and pay
      </button>
      <p :if={not @open?} class="mh-note">This shop is closed at the moment.</p>
      <p><a href="/products">Continue shopping</a></p>
    </form>
    """
  end

  defp delivery_label("pickup", %{"pickup_info" => ""}, _currency), do: "Pick it up, free"

  defp delivery_label("pickup", %{"pickup_info" => info}, _currency),
    do: "Pick it up, free: #{info}"

  defp delivery_label("shipping", %{"shipping_cents" => 0} = settings, _currency),
    do: "Free shipping" <> destinations(settings)

  defp delivery_label("shipping", settings, currency) do
    price = Products.format_price(settings["shipping_cents"], currency)
    "Shipping, #{price}" <> destinations(settings)
  end

  defp destinations(settings),
    do: " (to #{Enum.map_join(settings["countries"], ", ", &Shop.country_name/1)})"

  attr :order, :map, required: true
  attr :processing?, :boolean, required: true
  attr :settings, :map, required: true

  # Whoever has the address of this page sees it, so it says nothing about the customer.
  def order(assigns) do
    ~H"""
    <.styles />
    <div class="mh-shop mh-order">
      <p class="mh-note" role="status">{order_status(@order, @processing?)}</p>
      <p :if={@order.status == "pending" and not @processing?}>
        <a href={"/shop/orders/" <> @order.token}>Check again</a>
      </p>
      <p :if={@order.status == "canceled"}><a href="/shop/cart">Back to your cart</a></p>
      <ul class="mh-lines">
        <li :for={item <- @order.items}>
          <span>{item["quantity"]} × {item["name"]}</span>
          <span>
            {Products.format_price(item["quantity"] * item["price_cents"], @order.currency)}
          </span>
        </li>
        <li :if={@order.delivery == "shipping"}>
          <span>Shipping</span>
          <span>{Products.format_price(@order.shipping_cents, @order.currency)}</span>
        </li>
        <li class="mh-total">
          <span>Total</span>
          <span>{Products.format_price(@order.total_cents, @order.currency)}</span>
        </li>
      </ul>
      <p :if={@order.delivery == "pickup" and @settings["pickup_info"] != ""}>
        Pickup: {@settings["pickup_info"]}
      </p>
      <p :if={@settings["email"] != ""}>
        Questions? Write to <a href={"mailto:" <> @settings["email"]}>{@settings["email"]}</a>.
      </p>
      <p><a href="/products">Back to the products</a></p>
    </div>
    """
  end

  defp order_status(%{status: "pending"}, true),
    do: "Thank you! Your payment is on its way. We email you when it has arrived."

  defp order_status(%{status: "pending"}, false), do: "We haven't received your payment yet."

  defp order_status(%{status: "canceled"}, _processing?),
    do: "This order wasn't paid, so it was cancelled."

  defp order_status(%{status: "paid"}, _processing?),
    do: "Thank you! Your order is paid. A confirmation is on its way to your email."

  defp order_status(%{status: "fulfilled", delivery: "pickup"}, _processing?),
    do: "Your order is ready to be picked up."

  defp order_status(%{status: "fulfilled"}, _processing?), do: "Your order has been sent."
  defp order_status(%{status: "refunded"}, _processing?), do: "This order was refunded."
end
