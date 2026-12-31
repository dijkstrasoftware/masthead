defmodule Masthead.CLI.ModuleTools do
  @moduledoc """
  The CLI's tools for modules, offered while the `modules` feature is on. Same shape
  as `Masthead.CLI.Tools`, which runs them.

  Not here on purpose: buying and cancelling, what visitors sent with a form, and a shop's
  orders, refunds and Stripe account. Those stay with a person in the admin.
  """
  alias Masthead.{Forms, Modules, Products, Shop, Themes, Uploads}
  alias Masthead.Forms.Field
  alias Masthead.Themes.{Choices, Manifest, OptionValues, Support}

  @string %{type: "string"}
  @boolean %{type: "boolean"}
  @ref %{type: ["string", "integer"], description: "Its slug, or its id."}

  @form %{
    name: @string,
    slug: %{type: "string", description: "The address, /forms/<slug>. From the name by default."},
    intro: @string,
    button_label: @string,
    success_message: %{type: "string", description: "Shown after sending."},
    notify: %{type: "boolean", description: "Email each message to the members; true by default."},
    form_options: %{
      type: "object",
      description: "Values for the theme's form_options (get_theme)."
    },
    fields: %{
      type: "array",
      description: "All of its fields, in order.",
      items: %{
        type: "object",
        properties: %{
          label: @string,
          type: %{type: "string", enum: Field.types()},
          required: @boolean,
          options: %{type: "string", description: "For a select: one choice per line."}
        },
        required: ["label"]
      }
    }
  }

  @product %{
    name: @string,
    slug: %{
      type: "string",
      description: "The address, /products/<slug>. From the name by default."
    },
    summary: %{type: "string", description: "One sentence, for the list."},
    description: %{type: "string", description: "Markdown."},
    price: %{type: ["string", "null"], description: "Such as 12.50; null for no price."},
    category: @string,
    image_ids: %{
      type: "array",
      items: %{type: "integer"},
      description: "Uploads by id; the first is shown in the list."
    },
    available: %{type: "boolean", description: "false shows it as sold out."},
    published: %{type: "boolean", description: "Drafts (false, the default) aren't public."},
    position: %{type: "integer", description: "Lower comes first."},
    product_options: %{
      type: "object",
      description: "Values for the theme's product_options (get_theme)."
    },
    stock: %{
      type: ["integer", "null"],
      description: "How many are left. Orders are taken off it; null doesn't count."
    }
  }

  @shop %{
    email: %{type: "string", description: "Where customers can reach the shop. They see it."},
    terms_page: %{
      type: ["string", "null"],
      description: "Slug of the published page with the terms, linked in the cart."
    },
    pickup: %{type: "boolean", description: "Whether orders can be picked up."},
    pickup_info: %{type: "string", description: "Where and when."},
    shipping: %{type: "boolean", description: "Whether orders are shipped."},
    shipping_price: %{type: "string", description: "Per order, such as 4.95."},
    countries: %{
      type: "array",
      description: "Where to ship to.",
      items: %{type: "string", enum: Shop.countries()}
    }
  }

  @catalogue %{currency: %{type: "string", enum: Products.currencies()}}

  @shop_tools [
    {:read, "get_shop", "The shop's settings, whether it is open, and what is missing for that.",
     %{}, []},
    {:write, "update_shop",
     "Changes the shop's delivery and contact settings. Only what is given changes.", @shop, []}
  ]

  @tools [
    {:read, "list_modules",
     "Modules, such as forms and products: what they do and cost, which are on, and which the site's theme supports. A person adds them in the admin.",
     %{}, []},
    {:read, "list_forms", "The site's forms with their fields.", %{}, []},
    {:write, "create_form", "Makes a form. Needs the module forms.", @form, ["name", "fields"]},
    {:write, "update_form", "Changes a form. Only what is given changes; fields as a whole.",
     Map.put(@form, :form, @ref), ["form"]},
    {:write, "delete_form", "Deletes a form. One with messages only a person can delete.",
     %{form: @ref}, ["form"]},
    {:read, "get_catalogue", "The currency of the products.", %{}, []},
    {:write, "update_catalogue",
     "Changes the currency of the products. How they look is up to the theme (get_theme).",
     @catalogue, ["currency"]},
    {:read, "list_products", "The site's products, drafts too.", %{}, []},
    {:write, "create_product", "Makes a product. Needs the module products.", @product, ["name"]},
    {:write, "update_product", "Changes a product. Only what is given changes.",
     Map.put(@product, :product, @ref), ["product"]},
    {:write, "delete_product", "Deletes a product for good.", %{product: @ref}, ["product"]}
  ]

  def tools do
    cond do
      not Modules.enabled?() -> []
      Modules.for_sale?("ecommerce") -> @tools ++ @shop_tools
      true -> @tools
    end
  end

  def run("list_modules", site, _input) do
    on = for module <- Modules.list_on(site), do: module.key
    supported = Support.supported(Themes.get_theme(site.theme_id))
    {:ok, Enum.map(Modules.catalogue(), &module_view(&1, on, supported))}
  end

  def run("list_forms", site, _input) do
    with :ok <- check_on(site, "forms"),
         do: {:ok, site.id |> Forms.list_forms() |> Enum.map(&form_view/1)}
  end

  def run("create_form", site, input) do
    with :ok <- check_on(site, "forms"),
         {:ok, input} <- put_options(site, input, "form_options", %{}),
         {:ok, form} <- Forms.create_form(site, input),
         do: {:ok, form_view(form)}
  end

  def run("update_form", site, %{"form" => ref} = input) do
    with :ok <- check_on(site, "forms"),
         {:ok, form} <- find(Forms.list_forms(site.id), ref, "form"),
         {:ok, input} <- put_options(site, input, "form_options", form.form_options),
         {:ok, form} <- Forms.update_form(form, input),
         do: {:ok, form_view(form)}
  end

  def run("delete_form", site, %{"form" => ref}) do
    with :ok <- check_on(site, "forms"),
         {:ok, form} <- find(Forms.list_forms(site.id), ref, "form"),
         :ok <- check_empty(form),
         {:ok, _form} <- Forms.delete_form(form),
         do: {:ok, %{deleted: form.slug}}
  end

  def run("get_catalogue", site, _input) do
    with :ok <- check_on(site, "products"), do: {:ok, Products.settings(site)}
  end

  def run("update_catalogue", site, input) do
    with :ok <- check_on(site, "products"),
         :ok <- check_currency(input),
         {:ok, _row} <- Products.update_settings(site, input),
         do: {:ok, Products.settings(site)}
  end

  def run("list_products", site, _input) do
    with :ok <- check_on(site, "products"),
         do: {:ok, site.id |> Products.list_products() |> Enum.map(&product_view/1)}
  end

  def run("create_product", site, input) do
    with :ok <- check_on(site, "products"),
         :ok <- check_images(site, input),
         {:ok, input} <- put_options(site, input, "product_options", %{}),
         {:ok, product} <- Products.create_product(site, input),
         do: {:ok, product_view(product)}
  end

  def run("update_product", site, %{"product" => ref} = input) do
    with :ok <- check_on(site, "products"),
         :ok <- check_images(site, input),
         {:ok, product} <- find(Products.list_products(site.id), ref, "product"),
         {:ok, input} <- put_options(site, input, "product_options", product.product_options),
         {:ok, product} <- Products.update_product(product, input),
         do: {:ok, product_view(product)}
  end

  def run("delete_product", site, %{"product" => ref}) do
    with :ok <- check_on(site, "products"),
         {:ok, product} <- find(Products.list_products(site.id), ref, "product"),
         {:ok, _product} <- Products.delete_product(product),
         do: {:ok, %{deleted: product.slug}}
  end

  def run("get_shop", site, _input) do
    with :ok <- check_on(site, "ecommerce"), do: {:ok, shop_view(site)}
  end

  def run("update_shop", site, input) do
    with :ok <- check_on(site, "ecommerce"),
         {:ok, _row} <- update_shop(site, input),
         do: {:ok, shop_view(site)}
  end

  defp update_shop(site, input) do
    with {:error, errors} <- Shop.update_settings(site, input),
         do: {:error, Enum.map_join(errors, "; ", fn {key, message} -> "#{key}: #{message}" end)}
  end

  # Without the account: an agent has no use for it.
  defp shop_view(site) do
    settings = Shop.settings(site)

    settings
    |> Map.drop(~w(account_id account_ready shipping_cents))
    |> Map.merge(%{
      "shipping_price" => Products.Product.decimal(settings["shipping_cents"]),
      "open" => Shop.open?(site),
      "missing" => Shop.missing(settings)
    })
  end

  defp check_on(site, key) do
    if Modules.on?(site, key),
      do: :ok,
      else:
        {:error,
         "The module #{key} is off for this site. A person can add it in the admin, under Modules."}
  end

  defp check_empty(%{message_count: 0}), do: :ok

  defp check_empty(form),
    do:
      {:error,
       "#{form.slug} has #{form.message_count} messages. A person can delete it in the admin."}

  defp check_currency(%{"currency" => currency}) do
    if currency in Products.currencies(),
      do: :ok,
      else: {:error, "currency: must be one of #{Enum.join(Products.currencies(), ", ")}"}
  end

  defp check_currency(_input), do: :ok

  # The theme says which there are, and what they can hold.
  defp put_options(site, input, name, stored) when is_map_key(input, name) do
    fields =
      site |> Themes.manifest_for_site() |> Manifest.option_fields(String.to_existing_atom(name))

    case OptionValues.merge(fields, stored, input[name], &Choices.find(site, &1, &2)) do
      {:ok, values} -> {:ok, Map.put(input, name, values)}
      {:error, messages} -> {:error, Enum.map_join(messages, "\n", &"#{name}: #{&1}")}
    end
  end

  defp put_options(_site, input, _name, _stored), do: {:ok, input}

  defp find(records, ref, what) do
    case Enum.find(records, &(&1.slug == ref or to_string(&1.id) == to_string(ref))) do
      nil ->
        {:error,
         "#{what}: there is no #{ref}. There are: #{Enum.map_join(records, ", ", & &1.slug)}"}

      record ->
        {:ok, record}
    end
  end

  defp check_images(site, %{"image_ids" => ids}) when is_list(ids) do
    case Enum.reject(ids, &image?(site, &1)) do
      [] -> :ok
      wrong -> {:error, "image_ids: no such images: #{inspect(wrong)}"}
    end
  end

  defp check_images(_site, _input), do: :ok

  defp image?(site, id) when is_integer(id) and id in 1..9_223_372_036_854_775_807//1,
    do: Uploads.image?(Uploads.get_upload(site.id, id))

  defp image?(_site, _id), do: false

  defp module_view(module, on, supported) do
    %{
      module: module.key,
      name: module.name,
      description: module.description,
      on: module.key in on,
      available: module.available,
      in_theme: module.key in supported,
      cents_per_month: Modules.amount(module.key, "monthly")
    }
  end

  defp form_view(form) do
    %{
      id: form.id,
      name: form.name,
      slug: form.slug,
      path: "/forms/" <> form.slug,
      intro: form.intro,
      button_label: form.button_label,
      success_message: form.success_message,
      notify: form.notify,
      form_options: form.form_options,
      fields: Enum.map(form.fields, &Map.take(&1, [:label, :type, :required, :options]))
    }
  end

  defp product_view(product) do
    product
    |> Map.take(
      [:id, :name, :slug, :summary, :description, :category, :image_ids] ++
        [:available, :published, :position, :stock, :product_options]
    )
    |> Map.merge(%{
      price: if(product.price_cents, do: Products.Product.price_text(product)),
      path: "/products/" <> product.slug
    })
  end
end
