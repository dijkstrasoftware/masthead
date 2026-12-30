defmodule Masthead.Modules do
  @moduledoc """
  Modules: features an owner adds to one site, free or for a price a month
  (docs/2026-12-29-modules-spec.md). They are code in this release, not plugins.

  `on?/2` is the single source of truth for whether a site has a module; the
  sidebar, the admin pages and the public site all ask it. Everything is off
  unless the `modules` feature is on (`Masthead.Features`).

  Buying and cancelling go through `Masthead.Billing`. What a site has bought is
  written here by `sync/2`, from what the payment provider says.
  """
  import Ecto.Query

  alias Masthead.{Features, Licenses, Realtime, Repo, Sites}
  alias Masthead.Accounts.UserNotifier
  alias Masthead.Modules.{Event, SiteModule}
  alias Masthead.Sites.Site
  alias Masthead.Themes.Support

  # `monthly` is in cents, and nil for a free module. A year costs ten months.
  # `available` names the feature a module is behind until it is ready for everyone.
  @catalogue [
    %{
      key: "forms",
      name: "Forms",
      summary: "Contact, quote and order forms",
      description:
        "Build forms and pick them in your pages and theme. Messages arrive here and in your inbox. " <>
          "50 messages a month, or unlimited with a site license.",
      monthly: nil,
      available: true
    },
    %{
      key: "products",
      name: "Products",
      summary: "Show what you make or sell",
      description:
        "A catalogue with photos, prices and categories, on its own page and " <>
          "anywhere else on your site. Let visitors order through a form.",
      monthly: 500,
      available: true
    },
    %{
      key: "ecommerce",
      name: "Ecommerce",
      summary: "Sell online",
      description:
        "Everything in Products, plus a cart, online payments to your own account, and orders.",
      monthly: 1000,
      available: {:feature, "ecommerce"}
    },
    %{
      key: "bookings",
      name: "Bookings",
      summary: "Appointments and reservations",
      description:
        "Let visitors pick a time in your opening hours. Confirmations and reminders go out by email.",
      monthly: 500,
      available: {:feature, "bookings"}
    }
  ]

  @keys Enum.map(@catalogue, & &1.key)
  @free for %{monthly: nil, key: key} <- @catalogue, do: key
  @product_prefix "masthead_module_"
  # What a module has inside it.
  @includes %{"ecommerce" => ["products"]}

  def enabled?, do: Features.enabled?("modules")

  # ---- the catalogue ----

  def catalogue, do: Enum.map(@catalogue, &%{&1 | available: available?(&1.available)})
  def get(key), do: Enum.find(catalogue(), &(&1.key == key))

  defp available?({:feature, name}), do: Features.enabled?(name)
  defp available?(available), do: available

  @doc "The modules that are inside module `key`."
  def included(key), do: Map.get(@includes, key, [])

  @doc "The module of `site` that already brings `key` along, or nil."
  def included_in(%Site{} = site, key) do
    Enum.find(Map.keys(@includes), &(key in included(&1) and active?(fetch(site, &1))))
  end

  def free?(key), do: key in @free

  @doc "Whether an owner can add it today: not \"coming soon\", and the feature is on."
  def for_sale?(key) do
    module = get(key)
    enabled?() and module != nil and module.available
  end

  @doc "What a module costs in cents per `plan`: `MODULE_<KEY>_PRICE_<PLAN>_CENTS`, or the default."
  def amount(key, plan) do
    var = "MODULE_#{String.upcase(key)}_PRICE_#{String.upcase(plan)}_CENTS"

    case Integer.parse(System.get_env(var) || "") do
      {cents, ""} when cents > 0 -> cents
      _ -> default_amount(get(key).monthly, plan)
    end
  end

  defp default_amount(nil, _plan), do: 0
  defp default_amount(monthly, "yearly"), do: monthly * 10
  defp default_amount(monthly, "monthly"), do: monthly

  @doc "The provider's product id for a module, by which its line is recognised."
  def product_id(key), do: @product_prefix <> key

  @doc "The module a provider's product stands for; `:error` when it is not one."
  def key_for_product(@product_prefix <> key), do: {:ok, key}
  def key_for_product(_product), do: :error

  # ---- what a site has ----

  def list(%Site{id: site_id}) do
    Repo.all(from m in SiteModule, where: m.site_id == ^site_id, order_by: m.id)
  end

  def fetch(%Site{id: site_id}, key),
    do: Repo.get_by(SiteModule, site_id: site_id, module: key)

  @doc "Whether `site` can use module `key` right now."
  def on?(%Site{} = site, key),
    do: enabled?() and (active?(fetch(site, key)) or included_in(site, key) != nil)

  @doc "The site's working modules, as catalogue entries in catalogue order."
  def list_on(%Site{} = site), do: if(enabled?(), do: working(list(site)), else: [])

  defp working(rows) do
    active = for row <- rows, active?(row), key <- [row.module | included(row.module)], do: key
    Enum.filter(catalogue(), &(&1.key in active))
  end

  @doc "`on?/2` for a row already loaded, without the feature flag."
  def active?(%SiteModule{module: key, status: status}) when key in @free, do: status == "active"

  def active?(%SiteModule{status: status, expires_at: %DateTime{} = at})
      when status in ~w(active canceling),
      do: DateTime.after?(at, DateTime.utc_now())

  def active?(_row), do: false

  # ---- free modules, and gifts ----

  @doc "Adds a free module. Paid ones go through `Masthead.Billing.buy/4`."
  def add_free(%Site{} = site, key) when key in @free do
    with :ok <- check_for_sale(key),
         :ok <- Support.check_module(site, key),
         do: {:ok, change(site, key, %{status: "active", expires_at: nil})}
  end

  defp check_for_sale(key),
    do: if(for_sale?(key), do: :ok, else: {:error, "This module isn't available."})

  def remove_free(%Site{} = site, key) when key in @free,
    do: {:ok, change(site, key, %{status: "canceled"})}

  @doc "The modules a platform admin can give a site: the paid ones that exist by now."
  def giftable, do: Enum.filter(catalogue(), &(for_sale?(&1.key) and not free?(&1.key)))

  @doc """
  Gives a site a paid module for `months`, on top of what it has left. No payment.

  `{:error, :subscribed}` while the site pays for the module: the next renewal
  would overwrite the gift. `{:error, reason}` when the site's theme doesn't support it.
  """
  def gift(%Site{} = site, key, months)
      when key in @keys and key not in @free and is_integer(months) and months > 0 do
    row = fetch(site, key)

    with :ok <- if(subscribed?(row), do: {:error, :subscribed}, else: :ok),
         :ok <- Support.check_module(site, key),
         do: {:ok, extend(site, key, row, months)}
  end

  @doc "Whether the module is a line on a subscription that still bills or runs."
  def subscribed?(%SiteModule{subscription_id: id}), do: id != nil
  def subscribed?(nil), do: false

  defp extend(site, key, row, months) do
    base = if active?(row), do: row.expires_at, else: DateTime.utc_now(:second)
    attrs = %{status: "active", plan: "gift", expires_at: DateTime.shift(base, month: months)}
    change(site, key, attrs, "granted")
  end

  @doc "Merges `settings` into the module's own, also when it is on as part of another."
  def put_settings(%Site{} = site, key, settings) do
    row = fetch(site, key) || off(site, key)

    row
    |> Ecto.Changeset.change(settings: Map.merge(row.settings, settings))
    |> Repo.insert_or_update()
  end

  defp off(site, key), do: %SiteModule{site_id: site.id, module: key, status: "canceled"}

  def setting(%Site{} = site, key, name, default \\ nil) do
    case fetch(site, key) do
      %SiteModule{settings: %{^name => value}} -> value
      _ -> default
    end
  end

  # ---- what the payment provider says ----

  @doc """
  Writes a subscription, as the provider described it, onto the site's modules.

  Every line it has overwrites that module's state. A module that was a line on
  this subscription and no longer is, was cancelled: it stays on until the period
  that was paid for ends. So a repeated delivery changes nothing.
  """
  def sync(%Site{} = site, %{subscription_id: subscription_id} = event) do
    keys = event_keys(event)
    rows = list(site)

    for key <- keys, not stale?(event, find(rows, key)), do: change(site, key, line_state(event))

    for row <- rows, attached?(row, subscription_id), row.module not in keys do
      change(site, row.module, detached_state(row, keys))
    end

    :ok
  end

  defp event_keys(event) do
    for %{product: product} <- event[:items] || [],
        {:ok, key} <- [key_for_product(product)],
        key in @keys,
        do: key
  end

  defp find(rows, key), do: Enum.find(rows, &(&1.module == key))

  # The end of an old subscription says nothing about a module that has since
  # been bought again on a new one.
  defp stale?(%{type: :canceled} = event, %SiteModule{subscription_id: current}),
    do: current != event.subscription_id

  defp stale?(_event, _row), do: false

  defp attached?(row, subscription_id),
    do: subscription_id != nil and row.subscription_id == subscription_id

  defp line_state(event) do
    %{
      status: Licenses.status_for(event),
      plan: event.plan,
      expires_at: event.expires_at,
      subscription_id: if(event.type == :active, do: event.subscription_id)
    }
  end

  # A module that is now part of a larger one was paid back, so nothing is left of it.
  defp detached_state(row, keys) do
    swapped? = Enum.any?(keys, &(row.module in included(&1)))
    left? = row.status in ~w(active canceling) and not swapped?
    %{status: if(left?, do: "canceling", else: "canceled"), subscription_id: nil}
  end

  # ---- writing ----

  # The one place module state is written, with its history and its emails.
  defp change(site, key, attrs, kind \\ nil) do
    {:ok, row} = Repo.transact(fn -> write(site, key, attrs, kind) end)
    Realtime.settings_changed(site.id)
    row
  end

  defp write(site, key, attrs, kind) do
    # Serialises a webhook with the page that made the same change.
    Repo.one!(from s in Site, where: s.id == ^site.id, select: s.id, lock: "FOR UPDATE")
    old = fetch(site, key)

    row =
      (old || off(site, key))
      |> Ecto.Changeset.change(attrs)
      |> Repo.insert_or_update!()

    record(site, row, kind || kind(old, row))
    {:ok, row}
  end

  defp kind(old, new) do
    cond do
      not active?(old) and active?(new) -> started_kind(old)
      old == nil -> nil
      old.status != new.status and new.status == "active" -> "reactivated"
      old.status != new.status -> new.status
      later?(new.expires_at, old.expires_at) -> "renewed"
      true -> nil
    end
  end

  defp started_kind(%SiteModule{status: "past_due"}), do: "reactivated"
  defp started_kind(_old), do: "started"

  defp later?(%DateTime{} = new, %DateTime{} = old), do: DateTime.after?(new, old)
  defp later?(_new, _old), do: false

  defp record(_site, _row, nil), do: :ok

  defp record(site, row, kind) do
    Repo.insert!(%Event{
      site_id: site.id,
      module: row.module,
      kind: kind,
      plan: row.plan,
      amount_cents: charged(row),
      currency: Licenses.currency(),
      expires_at: row.expires_at,
      occurred_at: DateTime.utc_now(:second)
    })

    unless free?(row.module), do: tell_members(site, row, kind)
  end

  defp charged(%SiteModule{plan: plan, module: key}) when plan in ~w(monthly yearly),
    do: amount(key, plan)

  defp charged(_row), do: 0

  defp tell_members(site, row, kind) when kind in ~w(started canceling past_due) do
    for member <- Sites.list_members(site) do
      UserNotifier.deliver_module_changed(member, site, get(row.module).name, kind, row)
    end
  end

  defp tell_members(_site, _row, _kind), do: :ok

  # ---- limits ----

  @doc "Counts one use of a module this month and returns the new total."
  def count_use(%Site{id: site_id}, key) do
    row = %{site_id: site_id, module: key, month: this_month(), count: 1}

    {1, [%{count: count}]} =
      Repo.insert_all("module_usage", [row],
        on_conflict: [inc: [count: 1]],
        conflict_target: [:site_id, :module, :month],
        returning: [:count]
      )

    count
  end

  def uses_this_month(%Site{id: site_id}, key) do
    from(u in "module_usage",
      where: u.site_id == ^site_id and u.module == ^key and u.month == ^this_month(),
      select: u.count
    )
    |> Repo.one()
    |> Kernel.||(0)
  end

  defp this_month, do: Date.beginning_of_month(Date.utc_today())
end
