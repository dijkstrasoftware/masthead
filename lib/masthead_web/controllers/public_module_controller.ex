defmodule MastheadWeb.PublicModuleController do
  @moduledoc """
  The public pages modules have of their own: the catalogue, a product, a form.

  The site's theme draws them. A page the owner made at `/products` keeps that address,
  and without the module it's a plain 404.
  """
  use MastheadWeb, :controller

  import MastheadWeb.ModulePage, only: [show: 2, shown?: 2, own_page?: 2, hand_over: 2]

  alias Masthead.{Forms, Products}
  alias MastheadWeb.ViewTracker

  # ---- products ----

  def products(conn, params) do
    if shown?(conn, "products") and not own_page?(conn, "products"),
      do: show(conn, {:products, text(params["category"])}),
      else: hand_over(conn, "products")
  end

  def product(conn, %{"slug" => slug}) do
    site = conn.assigns.current_site
    product = if shown?(conn, "products"), do: Products.get_published(site.id, slug)

    if product,
      do: show(conn, {:product, product}),
      else: hand_over(conn, "products/" <> slug)
  end

  # ---- forms ----

  def form(conn, %{"slug" => slug} = params) do
    case find_form(conn, slug) do
      nil -> hand_over(conn, "forms/" <> slug)
      form -> show(conn, {:form, form, seen(params)})
    end
  end

  defp seen(params), do: %{about: text(params["about"]), sent?: is_map_key(params, "sent")}

  def submit(conn, %{"slug" => slug} = params) do
    case find_form(conn, slug) do
      nil -> hand_over(conn, "forms/" <> slug)
      form -> take_in(conn, form, params)
    end
  end

  defp take_in(conn, form, params) do
    cond do
      # Only a bot fills in what nobody can see. It may think that it worked.
      params["website"] not in [nil, ""] ->
        thank(conn, form)

      not Forms.valid_token?(form, text(params["token"]) || "") ->
        retry(conn, form, params, "try_again")

      true ->
        store(conn, form, params)
    end
  end

  defp store(conn, form, params) do
    site = conn.assigns.current_site
    opts = [about: text(params["about"]), sender_hash: ViewTracker.visitor_hash(conn, site.id)]

    case Forms.submit(site, form, params, opts) do
      {:ok, _message} -> thank(conn, form)
      {:error, :full} -> retry(conn, form, params, "no_room")
      {:error, :too_many} -> retry(conn, form, params, "too_many")
      {:error, errors} -> retry(conn, form, params, "check_fields", errors)
    end
  end

  # A redirect, so that reloading the page doesn't send the message twice.
  defp thank(conn, form), do: redirect(conn, to: "/forms/#{form.slug}?sent=1")

  defp retry(conn, form, params, problem, errors \\ %{}) do
    values = Map.filter(params, fn {_key, value} -> is_binary(value) end)
    sent = %{values: values, errors: errors, problem: problem, about: text(params["about"])}
    conn |> put_status(:unprocessable_entity) |> show({:form, form, sent})
  end

  defp find_form(conn, slug) do
    if shown?(conn, "forms"), do: Forms.get_form_by_slug(conn.assigns.current_site.id, slug)
  end

  defp text(value) when is_binary(value) and value != "", do: String.slice(value, 0, 2000)
  defp text(_value), do: nil
end
