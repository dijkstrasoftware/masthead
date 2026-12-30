defmodule Masthead.Themes.Choices do
  @moduledoc """
  What a site has to pick from, for the fields that take a file or something of a module.
  For callers that send JSON (`Masthead.Themes.OptionValues`); the admin shows a menu.
  """
  alias Masthead.{Bookings, Forms, Modules, Products, Uploads}
  alias Masthead.Themes.{FieldResolver, Support}

  @doc "The value to store for what `value` names on `site`, or `{:error, message}`."
  def find(site, "file", value) do
    id = id(value)

    if id && Uploads.get_upload(site.id, id),
      do: {:ok, to_string(id)},
      else: {:error, "must be the id of one of the site's uploads"}
  end

  def find(site, type, value) do
    module = Support.module_for_type(type)

    if Modules.on?(site, module),
      do: find_in(type, site, value),
      else: {:error, "needs the module #{module}, which is off for this site"}
  end

  defp find_in("form", site, value), do: site.id |> Forms.list_forms() |> named(value, "form")

  defp find_in("product", site, value),
    do: site.id |> Products.list_products() |> named(value, "product")

  # A service has no slug.
  defp find_in("service", site, value) do
    services =
      for service <- Bookings.list_services(site.id), do: %{id: service.id, slug: service.name}

    named(services, value, "service")
  end

  defp find_in("products", site, value) do
    categories = site.id |> Products.list_products() |> Products.categories()
    choices = ["all" | Enum.map(categories, &("category:" <> &1))]

    if value in choices,
      do: {:ok, value},
      else: {:error, "must be one of #{Enum.join(choices, ", ")}"}
  end

  defp named(records, value, what) do
    case Enum.find(records, &(&1.slug == value or &1.id == id(value))) do
      nil -> {:error, "must be a #{what} of the site: #{listed(records)}"}
      record -> {:ok, to_string(record.id)}
    end
  end

  defp listed([]), do: "there are none"
  defp listed(records), do: Enum.map_join(records, ", ", & &1.slug)

  defp id(value) when is_integer(value) or is_binary(value),
    do: value |> to_string() |> FieldResolver.id()

  defp id(_value), do: nil
end
