defmodule Masthead.Payments.Local do
  @moduledoc """
  A payment provider that isn't one: for trying out buying and cancelling on your
  own machine. Checkout and the billing portal are pages of the app itself
  (`MastheadWeb.DevBillingController`), and no money moves.

  It keeps no state. The subscription is read back from what the site has, so it
  survives a restart of the server.
  """
  @behaviour Masthead.Payments

  alias Masthead.{Licenses, Modules, Repo}
  alias Masthead.Sites.Site

  @license_product "masthead_license"

  @impl true
  def checkout_url(params) do
    query = Map.take(params, [:site_id, :plan, :product_id, :product_name, :amount, :return_url])
    {:ok, page(params.return_url, "/dev/checkout", query)}
  end

  @impl true
  def portal_url(%{customer_id: nil}), do: {:error, "this site has no billing account yet"}

  def portal_url(%{customer_id: "local_" <> site_id, return_url: return_url}),
    do: {:ok, page(return_url, "/dev/billing", %{site_id: site_id, return_url: return_url})}

  def portal_url(_params), do: {:error, "this site was not billed locally"}

  defp page(return_url, path, query),
    do: return_url |> URI.merge(path <> "?" <> URI.encode_query(query)) |> to_string()

  @impl true
  def parse_event(_body, _headers), do: :ignore

  @doc "The subscription a finished checkout starts."
  def started(site_id, plan, product_id) do
    %{
      type: :active,
      site_id: site_id,
      plan: plan,
      status: "active",
      customer_id: "local_#{site_id}",
      subscription_id: "local_#{site_id}_#{System.unique_integer([:positive])}",
      cancels_at_period_end: false,
      expires_at: period_end(plan),
      items: [item(product_id)]
    }
  end

  defp period_end("yearly"), do: DateTime.shift(DateTime.utc_now(:second), year: 1)
  defp period_end(_monthly), do: DateTime.shift(DateTime.utc_now(:second), month: 1)

  @impl true
  def fetch_subscription("local_" <> rest = id) do
    [site_id, _number] = String.split(rest, "_")
    site = Repo.get!(Site, site_id)

    case lines(site, id) do
      [] -> {:error, "there is no such subscription"}
      lines -> {:ok, subscription(site, id, lines)}
    end
  end

  def fetch_subscription(_id), do: {:error, "this site was not billed locally"}

  # {product, status, plan, expires_at} of everything billed by this subscription.
  defp lines(site, id) do
    license =
      if site.license_subscription_id == id,
        do: [{@license_product, site.license_status, site.license_plan, site.license_expires_at}],
        else: []

    modules =
      for row <- Modules.list(site),
          row.subscription_id == id,
          do: {Modules.product_id(row.module), row.status, row.plan, row.expires_at}

    license ++ modules
  end

  defp subscription(site, id, [{_product, status, plan, expires_at} | _] = lines) do
    %{
      type: :active,
      site_id: site.id,
      plan: plan,
      status: if(status == "past_due", do: "past_due", else: "active"),
      customer_id: "local_#{site.id}",
      subscription_id: id,
      cancels_at_period_end: status == "canceling",
      expires_at: expires_at,
      items: Enum.map(lines, fn {product, _, _, _} -> item(product) end)
    }
  end

  defp item(product_id), do: %{id: product_id, product: product_id}

  @impl true
  def update_subscription(id, changes) do
    with {:ok, sub} <- fetch_subscription(id), do: {:ok, change(sub, changes)}
  end

  defp change(sub, changes) do
    removed = changes[:remove] || []
    added = for line <- List.wrap(changes[:add]), do: item(line.product_id)

    %{
      sub
      | items: Enum.reject(sub.items, &(&1.id in removed)) ++ added,
        cancels_at_period_end: Map.get(changes, :ending, sub.cancels_at_period_end)
    }
  end

  @doc "What can happen to a subscription outside the app, for the pretend portal."
  def simulate(site, what) do
    with {:ok, sub} <- fetch_subscription(Masthead.Billing.subscription_id(site) || ""),
         do: sub |> happen(what) |> Licenses.apply_event()
  end

  defp happen(sub, "cancel"), do: %{sub | cancels_at_period_end: true}
  defp happen(sub, "resume"), do: %{sub | cancels_at_period_end: false}
  defp happen(sub, "fail"), do: %{sub | status: "past_due"}
  defp happen(sub, "pay"), do: %{sub | status: "active"}
  defp happen(sub, "renew"), do: %{sub | expires_at: period_end(sub.plan)}
  defp happen(sub, "end"), do: %{sub | type: :canceled, status: "canceled"}
end
