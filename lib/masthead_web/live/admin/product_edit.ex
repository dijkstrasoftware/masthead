defmodule MastheadWeb.AdminLive.ProductEdit do
  @moduledoc "Making and changing a product."
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, {:module_on, "products"}}

  import MastheadWeb.AdminLive.Components
  import MastheadWeb.AdminLive.ThemeOptions, only: [theme_options: 1, theme_options_picker: 1]
  alias Masthead.Products
  alias Masthead.Products.Product
  alias MastheadWeb.AdminLive.ThemeOptions

  @impl true
  def mount(params, _session, socket) do
    product = load(socket.assigns.site, params)
    title = if product.id, do: "Edit product", else: "New product"

    {:ok,
     socket
     |> assign(
       page_title: title,
       title: title,
       product: product,
       currency: Products.settings(socket.assigns.site)["currency"],
       shop?: Masthead.Modules.on?(socket.assigns.site, "ecommerce"),
       categories: socket.assigns.site.id |> Products.list_products() |> Products.categories(),
       slug: product.slug
     )
     |> assign_images(product.image_ids)
     |> ThemeOptions.init(:product_options, product.product_options)
     |> assign_form(Products.change_product(product))}
  end

  defp load(site, %{"id" => id}),
    do: site.id |> Products.get_product!(id) |> Product.with_price_text()

  defp load(_site, _params), do: %Product{price: ""}

  defp assign_images(socket, ids) do
    urls = Products.image_urls(socket.assigns.site.id, [%{id: :this, image_ids: ids}])[:this]
    assign(socket, image_ids: ids, image_urls: urls)
  end

  defp assign_form(socket, changeset), do: assign(socket, form: to_form(changeset, as: :product))

  @impl true
  def handle_event("validate", %{"product" => params}, socket) do
    changeset = Products.change_product(socket.assigns.product, params)

    {:noreply,
     socket
     |> assign(slug: params["slug"])
     |> ThemeOptions.merge(params["product_options"])
     |> assign_form(%{changeset | action: :validate})}
  end

  def handle_event("remove_image", %{"index" => index}, socket) do
    ids = List.delete_at(socket.assigns.image_ids, String.to_integer(index))
    {:noreply, assign_images(socket, ids)}
  end

  def handle_event("save", %{"product" => params}, socket) do
    site = socket.assigns.site
    socket = ThemeOptions.merge(socket, params["product_options"])

    params =
      Map.merge(params, %{
        "image_ids" => socket.assigns.image_ids,
        "product_options" => ThemeOptions.values(socket)
      })

    case save(site, socket.assigns.product, params) do
      {:ok, product} ->
        {:noreply,
         socket
         |> put_flash(:info, "#{product.name} is saved.")
         |> push_navigate(to: ~p"/#{site.slug}/products")}

      {:error, changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  defp save(site, %Product{id: nil}, params), do: Products.create_product(site, params)
  defp save(_site, product, params), do: Products.update_product(product, params)

  @impl true
  def handle_info({:file_picked, %Masthead.Uploads.Upload{id: id}, _context}, socket),
    do: {:noreply, assign_images(socket, kept(socket) ++ [id])}

  def handle_info(_message, socket), do: {:noreply, socket}

  defp kept(socket), do: Enum.take(socket.assigns.image_ids, 11)

  attr :field, :map, required: true

  defp error(assigns) do
    ~H"""
    <span :for={{message, _opts} <- @field.errors} class="error">{message}</span>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title={@title}
      width={:narrow}
      parents={[{"Products", ~p"/#{@site.slug}/products"}]}
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:products}
    >
      <.form
        for={@form}
        id="product-editor"
        phx-change="validate"
        phx-submit="save"
        class="form settings-form"
      >
        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Product</h2>
            <p>What visitors see in the catalogue.</p>
          </header>
          <div class="settings-fields">
            <label>
              Name
              <input
                type="text"
                name="product[name]"
                value={@form[:name].value}
                maxlength="150"
                phx-debounce="300"
              />
              <.error field={@form[:name]} />
            </label>
            <label>
              Price in {@currency}
              <input
                type="text"
                inputmode="decimal"
                name="product[price]"
                value={@form[:price].value}
                placeholder="12.50"
                phx-debounce="blur"
              />
              <small>Leave this empty to show no price.</small>
              <.error field={@form[:price]} />
            </label>
            <label>
              Category
              <input
                type="text"
                name="product[category]"
                value={@form[:category].value}
                maxlength="60"
                list="product-categories"
                phx-debounce="300"
              />
              <datalist id="product-categories">
                <option :for={category <- @categories} value={category}></option>
              </datalist>
            </label>
            <label>
              In short
              <input
                type="text"
                name="product[summary]"
                value={@form[:summary].value}
                maxlength="250"
                phx-debounce="300"
              />
            </label>
            <label>
              Description <textarea
                name="product[description]"
                rows="7"
                phx-debounce="300"
                phx-no-format
              >{"\n" <> to_string(@form[:description].value)}</textarea>
              <small>Markdown works here.</small>
            </label>
          </div>
        </section>

        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Photos</h2>
            <p>The first one is shown in the catalogue.</p>
          </header>
          <div class="settings-fields">
            <div class="product-photos">
              <div :for={{url, index} <- Enum.with_index(@image_urls)} class="product-photo">
                <img src={url} alt="" />
                <button
                  type="button"
                  class="btn btn-sm"
                  phx-click="remove_image"
                  phx-value-index={index}
                >
                  Remove
                </button>
              </div>
            </div>
            <div>
              <button
                type="button"
                class="btn"
                phx-click="open"
                phx-target="#product-file-picker"
                disabled={length(@image_ids) >= 12}
              >
                Add a photo
              </button>
            </div>
          </div>
        </section>

        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Publishing</h2>
            <p>Drafts aren't visible to visitors.</p>
          </header>
          <div class="settings-fields">
            <label class="check-line">
              <input type="hidden" name="product[published]" value="false" />
              <input
                type="checkbox"
                name="product[published]"
                value="true"
                checked={@form[:published].value in [true, "true"]}
              /> Published
            </label>
            <label class="check-line">
              <input type="hidden" name="product[available]" value="false" />
              <input
                type="checkbox"
                name="product[available]"
                value="true"
                checked={@form[:available].value in [true, "true"]}
              /> Available; untick when it is sold out
            </label>
            <label :if={@shop? or @form[:stock].value not in [nil, ""]}>
              In stock
              <input
                type="number"
                name="product[stock]"
                value={@form[:stock].value}
                min="0"
                phx-debounce="blur"
              />
              <small>
                Orders are taken off it, and at 0 it is sold out. Leave it empty to not count.
              </small>
              <.error field={@form[:stock]} />
            </label>
            <label>
              Address
              <input
                type="text"
                name="product[slug]"
                value={@slug}
                placeholder="from the name"
                phx-debounce="blur"
              />
              <small>The product's own page is at /products/ followed by this.</small>
              <.error field={@form[:slug]} />
            </label>
            <label>
              Position
              <input
                type="number"
                name="product[position]"
                value={@form[:position].value}
                phx-debounce="blur"
              />
              <small>Lower numbers come first; equal ones are sorted by name.</small>
              <.error field={@form[:position]} />
            </label>
          </div>
        </section>

        <.theme_options options={@theme_options} prefix="product[product_options]" />

        <div class="save-bar">
          <.link navigate={~p"/#{@site.slug}/products"} class="btn">Cancel</.link>
          <button type="submit" class="btn btn-primary" data-shortcut="save">Save product</button>
        </div>
      </.form>

      <.live_component
        module={MastheadWeb.AdminLive.FilePicker}
        id="product-file-picker"
        site={@site}
        accept={~w(.png .jpg .jpeg .gif .webp .svg)}
        images_only
        title="Choose a photo"
      />
      <.theme_options_picker site={@site} />
    </.shell>
    """
  end
end
