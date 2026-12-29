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
  """

  @doc "A component as a string, to put in a page's body."
  def to_html(rendered), do: rendered |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()

  # Theme pages have no head to put this in.
  defp styles(assigns) do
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
          <span :if={not product.available} class="mh-soldout">Sold out</span>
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
      <p :if={not @product.available} class="mh-soldout"><strong>Sold out</strong></p>
      <p :if={@product.available and @order_path != nil}>
        <a class="mh-button" href={@order_path}>Order</a>
      </p>
      <p><a href="/products">All products</a></p>
    </div>
    """
  end
end
