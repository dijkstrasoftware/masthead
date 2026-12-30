defmodule MastheadWeb.AdminLive.ProductIndex do
  @moduledoc "A site's catalogue, and how it is shown."
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, {:module_on, "products"}}

  import MastheadWeb.AdminLive.Components
  alias Masthead.{Content, Forms, Modules, Products}

  @impl true
  def mount(_params, _session, socket) do
    site = socket.assigns.site

    {:ok,
     socket
     |> assign(
       page_title: "Products — #{site.name}",
       settings: Products.settings(site),
       forms: if(Modules.on?(site, "forms"), do: Forms.list_forms(site.id), else: []),
       address_taken?: Content.get_published_page_by_slug(site.id, "products") != nil
     )
     |> reload()}
  end

  defp reload(socket) do
    site_id = socket.assigns.site.id
    products = Products.list_products(site_id)
    assign(socket, products: products, images: Products.image_urls(site_id, products))
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    {:ok, product} =
      socket.assigns.site.id |> Products.get_product!(id) |> Products.delete_product()

    {:noreply, socket |> reload() |> put_flash(:info, "#{product.name} is deleted.")}
  end

  def handle_event("save_settings", %{"settings" => params}, socket) do
    site = socket.assigns.site

    settings = %{
      "title" => params["title"],
      "currency" => params["currency"],
      "show_in_nav" => params["show_in_nav"] == "true",
      "order_form" => params["order_form"]
    }

    {:ok, _row} = Products.update_settings(site, settings)

    {:noreply,
     socket
     |> assign(settings: Products.settings(site))
     |> put_flash(:info, "Catalogue settings saved.")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title="Products"
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:products}
    >
      <:actions>
        <.link navigate={~p"/#{@site.slug}/products/new"} class="btn btn-primary btn-add">
          <span class="btn-add-icon" aria-hidden="true">+</span>
          <span class="btn-add-label">New product</span>
        </.link>
      </:actions>

      <p :if={@address_taken?} class="module-notice">
        This site has a page at /products, which visitors see instead of the catalogue. Put
        <code>[products]</code>
        on that page, or give it another address.
      </p>

      <table :if={@products != []} class="table table-cards">
        <thead>
          <tr>
            <th>Product</th>
            <th>Price</th>
            <th>Category</th>
            <th>Status</th>
            <th class="actions-cell"></th>
          </tr>
        </thead>
        <tbody>
          <tr
            :for={product <- @products}
            id={"product-#{product.id}"}
            class="row-link"
            phx-click={JS.navigate(~p"/#{@site.slug}/products/#{product.id}/edit")}
          >
            <td>
              <div class="product-cell">
                <img :if={@images[product.id] != []} src={hd(@images[product.id])} alt="" />
                <div>
                  <span class="row-title">{product.name}</span>
                  <div class="muted">/products/{product.slug}</div>
                </div>
              </div>
            </td>
            <td data-label="Price">
              {Products.format_price(product.price_cents, @settings["currency"]) || "—"}
            </td>
            <td data-label="Category">{product.category}</td>
            <td data-label="Status">
              <span class={["pill", if(product.published, do: "pill-live", else: "pill-draft")]}>
                {if product.published, do: "Published", else: "Draft"}
              </span>
              <span :if={Products.Product.sold_out?(product)} class="pill pill-warn">Sold out</span>
              <span :if={product.available and (product.stock || 0) > 0} class="muted">
                {product.stock} left
              </span>
            </td>
            <td class="actions-cell">
              <div class="row-actions">
                <button
                  type="button"
                  phx-click={JS.navigate(~p"/#{@site.slug}/products/#{product.id}/edit")}
                  class="btn btn-sm"
                >
                  Edit
                </button>
                <button
                  type="button"
                  phx-click="delete"
                  phx-value-id={product.id}
                  data-confirm={"Delete #{product.name}?"}
                  class="btn btn-danger btn-sm"
                >
                  Delete
                </button>
              </div>
            </td>
          </tr>
        </tbody>
      </table>

      <div :if={@products == []} class="empty-state">
        <h2>No products yet</h2>
        <p>Published products are at /products, and in your site's menu.</p>
        <.link navigate={~p"/#{@site.slug}/products/new"} class="btn btn-primary">
          + New product
        </.link>
      </div>

      <form
        phx-submit="save_settings"
        id="catalogue-settings"
        class="form settings-form module-settings"
      >
        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Catalogue</h2>
            <p>
              Show products on any page with <code>[products]</code>, or one category with <code>[products:Cakes]</code>.
            </p>
          </header>
          <div class="settings-fields">
            <label>
              Title
              <input type="text" name="settings[title]" value={@settings["title"]} maxlength="60" />
            </label>
            <label>
              Currency
              <select name="settings[currency]">
                {Phoenix.HTML.Form.options_for_select(Products.currencies(), @settings["currency"])}
              </select>
            </label>
            <label>
              Order button
              <select name="settings[order_form]">
                {Phoenix.HTML.Form.options_for_select(
                  [{"None", ""} | Enum.map(@forms, &{"Opens the form #{&1.name}", &1.slug})],
                  @settings["order_form"]
                )}
              </select>
              <small :if={@forms == []}>
                Needs a form:
                <.link navigate={~p"/#{@site.slug}/modules"}>add the Forms module</.link>
                and make one.
              </small>
            </label>
            <label class="check-line">
              <input
                type="checkbox"
                name="settings[show_in_nav]"
                value="true"
                checked={@settings["show_in_nav"]}
              /> Show in the site's menu
            </label>
            <div><button type="submit" class="btn btn-primary">Save</button></div>
          </div>
        </section>
      </form>
    </.shell>
    """
  end
end
