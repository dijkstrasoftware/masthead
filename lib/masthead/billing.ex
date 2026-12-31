defmodule Masthead.Billing do
  @moduledoc """
  Buying and cancelling what a site pays for: its license and its modules.

  A site has one subscription, and each of those is a line on it. The first
  purchase goes through the provider's checkout, which starts the subscription;
  the next ones are added to it. `key` is `"license"` or a module's key.

  Before changing a subscription it is read from the provider, so a missed
  webhook can't lead to a wrong charge. The answer goes through
  `Masthead.Licenses.apply_event/1`, exactly as its webhook will again later.
  """
  import Ecto.Query

  alias Masthead.{Licenses, Modules, Payments, Repo}
  alias Masthead.Modules.SiteModule
  alias Masthead.Sites.Site
  alias Masthead.Themes.Support

  @license_product "masthead_license"
  @intervals %{"monthly" => "month", "yearly" => "year"}

  @doc """
  Buys `key`, or takes back its cancellation. Answers `{:ok, url}`: where to send
  the browser, which is `return_url` itself when nothing is left to pay.
  """
  def buy(%Site{} = site, key, plan, return_url) when is_map_key(@intervals, plan) do
    cond do
      key == "license" ->
        start_or_add(site, key, plan, return_url)

      not Modules.for_sale?(key) or Modules.free?(key) ->
        {:error, "This module can't be bought."}

      Modules.included_in(site, key) != nil ->
        {:error, "This site already has this module."}

      true ->
        with :ok <- Support.check_module(site, key), do: start_or_add(site, key, plan, return_url)
    end
  end

  def buy(_site, _key, _plan, _return_url), do: {:error, "Choose monthly or yearly."}

  @doc "Ends `key` when the period that was paid for does."
  def cancel(%Site{} = site, key) do
    case subscription_of(site, key) do
      nil -> {:error, "This has already been cancelled."}
      id -> with({:ok, sub} <- Payments.fetch_subscription(id), do: cancel_line(site, key, sub))
    end
  end

  @doc "The plan the site is already billed by, which everything else has to follow; or nil."
  def current_plan(%Site{} = site) do
    case subscription_id(site) do
      nil -> nil
      id -> plan_of(site, id)
    end
  end

  @doc "The id of the site's running subscription, or nil."
  def subscription_id(%Site{} = site),
    do: subscription_of(site, "license") || module_subscription(site)

  @doc "Whether the license shares its subscription with a module, and can be cancelled apart."
  def license_beside_modules?(%Site{license_subscription_id: nil}), do: false

  def license_beside_modules?(%Site{id: site_id, license_subscription_id: id}) do
    Repo.exists?(from m in SiteModule, where: m.site_id == ^site_id and m.subscription_id == ^id)
  end

  defp subscription_of(site, "license"),
    do: Repo.one(from s in Site, where: s.id == ^site.id, select: s.license_subscription_id)

  defp subscription_of(site, key) do
    case Modules.fetch(site, key) do
      nil -> nil
      row -> row.subscription_id
    end
  end

  defp module_subscription(site) do
    from(m in SiteModule,
      where: m.site_id == ^site.id and not is_nil(m.subscription_id),
      select: m.subscription_id,
      limit: 1
    )
    |> Repo.one()
  end

  defp plan_of(site, id) do
    from(m in SiteModule,
      where: m.site_id == ^site.id and m.subscription_id == ^id,
      select: m.plan,
      limit: 1
    )
    |> Repo.one()
    |> Kernel.||(Repo.one(from s in Site, where: s.id == ^site.id, select: s.license_plan))
  end

  # ---- buying ----

  defp start_or_add(site, key, plan, return_url) do
    case subscription_id(site) do
      nil -> checkout(site, key, plan, return_url)
      id -> read_and_add(site, id, key, plan, return_url)
    end
  end

  defp checkout(site, key, plan, return_url) do
    key
    |> line(plan)
    |> Map.merge(%{
      site_id: site.id,
      plan: plan,
      customer_id: site.payment_customer_id,
      return_url: return_url
    })
    |> Payments.checkout_url()
  end

  defp read_and_add(site, id, key, plan, return_url) do
    case Payments.fetch_subscription(id) do
      {:ok, %{type: :canceled} = ended} ->
        apply_and(ended, fn -> checkout(site, key, plan, return_url) end)

      {:ok, sub} ->
        add_line(site, key, plan, sub, return_url)

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp add_line(site, key, plan, sub, return_url) do
    case decide(site, key, plan, sub) do
      {:error, reason} -> {:error, reason}
      :nothing -> apply_and(sub, fn -> {:ok, done(return_url)} end)
      changes -> send_changes(sub, changes, return_url)
    end
  end

  defp decide(site, key, plan, sub) do
    listed? = has_line?(sub, key)
    ending? = sub.cancels_at_period_end

    cond do
      sub.status == "past_due" ->
        {:error, "The last payment failed. Update the card under Manage billing first."}

      listed? and not ending? ->
        :nothing

      listed? ->
        %{ending: false, remove: other_lines(sub, key)}

      paid_until_end?(site, key, sub) and ending? ->
        %{add: line(key, sub.plan), ending: false, remove: other_lines(sub, key)}

      paid_until_end?(site, key, sub) ->
        %{add: line(key, sub.plan)}

      ending? ->
        {:error, "This site's subscription is set to end. Resume it under Manage billing first."}

      sub.plan != plan ->
        {:error, "This site is billed #{sub.plan}, so this has to be #{sub.plan} too."}

      true ->
        %{add: line(key, plan), charge_now: true, remove: replaced_lines(sub, key)}
    end
  end

  # Cancelled, but the current period was already paid: taking it back is free.
  defp paid_until_end?(site, key, sub) do
    case paid_until(site, key) do
      %DateTime{} = until -> DateTime.compare(until, sub.expires_at) != :lt
      nil -> false
    end
  end

  defp paid_until(site, "license") do
    site = Repo.get!(Site, site.id)
    if Licenses.canceled?(site), do: site.license_expires_at
  end

  defp paid_until(site, key) do
    row = Modules.fetch(site, key)
    if Modules.active?(row) and row.status == "canceling", do: row.expires_at
  end

  defp send_changes(sub, changes, return_url) do
    case Payments.update_subscription(sub.subscription_id, changes) do
      {:ok, updated} -> apply_and(updated, fn -> {:ok, done(return_url)} end)
      {:pay, url} -> {:ok, url}
      {:error, reason} -> {:error, reason}
    end
  end

  defp done(return_url), do: return_url <> "?checkout=success"

  # ---- cancelling ----

  defp cancel_line(site, key, sub) do
    case Payments.update_subscription(sub.subscription_id, removal(key, sub)) do
      {:ok, updated} -> apply_and(updated, fn -> {:ok, Repo.get!(Site, site.id)} end)
      {:error, reason} -> {:error, reason}
    end
  end

  # A subscription can't be left without lines, so the last one ends the whole.
  defp removal(key, sub) do
    case other_lines(sub, key) do
      [] -> %{ending: true}
      _others -> %{remove: lines(sub, key)}
    end
  end

  # ---- lines ----

  defp apply_and(event, next) do
    with {:ok, _site} <- Licenses.apply_event(event), do: next.()
  end

  defp has_line?(sub, key), do: Enum.any?(sub.items, &(key_of(&1) == key))
  defp lines(sub, key), do: for(item <- sub.items, key_of(item) == key, do: item.id)
  defp other_lines(sub, key), do: for(item <- sub.items, key_of(item) != key, do: item.id)

  # Modules that come with the new one. Their unused days are taken off its price.
  defp replaced_lines(sub, key), do: Enum.flat_map(Modules.included(key), &lines(sub, &1))

  defp key_of(%{product: product}) do
    case Modules.key_for_product(product) do
      {:ok, key} -> key
      :error -> "license"
    end
  end

  defp line("license", plan) do
    %{
      product_id: @license_product,
      product_name: "Masthead site license",
      amount: Licenses.amount(plan),
      currency: Licenses.currency(),
      interval: @intervals[plan]
    }
  end

  defp line(key, plan) do
    %{
      product_id: Modules.product_id(key),
      product_name: "Masthead #{Modules.get(key).name}",
      amount: Modules.amount(key, plan),
      currency: Licenses.currency(),
      interval: @intervals[plan]
    }
  end
end
