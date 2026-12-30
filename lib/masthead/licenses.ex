defmodule Masthead.Licenses do
  @moduledoc """
  Per-site licensing. A site is either *free* (forever, no expiry) or
  *licensed* — an active subscription with a period end.

  `paid?/1` is the single source of truth: every gate and every badge routes
  through it, so there is exactly one definition of "is this site paid".

  Prices come from the environment as amounts in cents, so a deployment sets
  a number rather than provisioning products at the provider (the Stripe
  adapter mints the price inline per checkout).
  """
  import Ecto.Query

  alias Masthead.{Modules, Payments, Realtime, Repo}
  alias Masthead.Licenses.Event
  alias Masthead.Sites.Site

  @plans %{
    "monthly" => %{
      interval: "month",
      var: "LICENSE_PRICE_MONTHLY_CENTS",
      default: 500,
      label: "month"
    },
    "yearly" => %{
      interval: "year",
      var: "LICENSE_PRICE_YEARLY_CENTS",
      default: 5000,
      label: "year"
    }
  }

  @doc "True while the site has an active subscription that has not run out."
  def paid?(%Site{license_status: status, license_expires_at: %DateTime{} = at})
      when status in ~w(active canceling),
      do: DateTime.after?(at, DateTime.utc_now())

  def paid?(%Site{}), do: false

  @doc "Query twin of `paid?/1` for reporting: narrows a `Site` query to paid sites."
  def where_paid(query) do
    now = DateTime.utc_now()

    where(
      query,
      [s],
      s.license_status in ~w(active canceling) and s.license_expires_at > ^now
    )
  end

  @doc """
  Cancelling leaves the site licensed until the period it already paid for
  runs out, so `paid?/1` stays true and this is what flags the wind-down.
  """
  def canceled?(%Site{license_status: "canceling"} = site), do: paid?(site)
  def canceled?(%Site{}), do: false

  @doc "Plans keyed by name, each with its price in cents. Ordered monthly first."
  def plans do
    Enum.map(~w(monthly yearly), fn name ->
      plan = @plans[name]
      {name, %{plan | var: nil} |> Map.put(:amount, amount(name)) |> Map.put(:name, name)}
    end)
  end

  def amount(name) do
    %{var: var, default: default} = @plans[name]

    case Integer.parse(System.get_env(var) || "") do
      {cents, ""} when cents > 0 -> cents
      _ -> default
    end
  end

  def currency, do: System.get_env("LICENSE_CURRENCY", "eur")

  @doc "Formats an amount in cents for display, e.g. `500` -> `\"€5\"`."
  def format(cents) do
    symbol() <>
      if rem(cents, 100) == 0,
        do: Integer.to_string(div(cents, 100)),
        else: :erlang.float_to_binary(cents / 100, decimals: 2)
  end

  @doc """
  Cents saved over a year by paying yearly instead of monthly, or nil when
  the yearly plan is not actually cheaper.
  """
  def yearly_saving do
    saving = 12 * amount("monthly") - amount("yearly")
    if saving > 0, do: saving
  end

  @doc "Short status word for the overview chip and the settings section."
  def label(%Site{} = site), do: if(paid?(site), do: "Paid", else: "Free")

  def pill_class(%Site{} = site) do
    cond do
      canceled?(site) -> "pill-warn"
      paid?(site) -> "pill-ok"
      true -> "pill-draft"
    end
  end

  @doc """
  The plans this site can take the license on. A site that already pays for
  something gets only the plan it is billed by: one subscription, one period.
  """
  def plans_for(%Site{} = site) do
    current = Masthead.Billing.current_plan(site)
    Enum.filter(plans(), fn {name, _plan} -> current in [nil, name] end)
  end

  @doc "Buys the license on `plan`, returning where to send the browser."
  def checkout_url(%Site{} = site, plan, return_url) when is_map_key(@plans, plan),
    do: Masthead.Billing.buy(site, "license", plan, return_url)

  @doc "Opens the provider's hosted billing portal to cancel or update a card."
  def portal_url(%Site{} = site, return_url) do
    Payments.portal_url(%{customer_id: site.payment_customer_id, return_url: return_url})
  end

  @doc """
  Verifies and applies one provider webhook. `:ok` for events we deliberately
  ignore, so the provider is never told to retry them.
  """
  def handle_webhook(raw_body, headers) do
    case Payments.parse_event(raw_body, headers) do
      {:ok, event} -> apply_event(event)
      :ignore -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Writes a normalised subscription event onto its site: the license here, the
  modules through `Masthead.Modules.sync/2`. Every field is an absolute overwrite
  of derived state and the end dates expire by themselves, so a replayed or
  out-of-order delivery heals itself — which is why there is no processed-events
  table.
  """
  def apply_event(%{site_id: site_id} = event) do
    case Repo.get(Site, site_id) do
      nil -> {:error, "webhook for unknown site #{site_id}"}
      site -> write_all(site, event)
    end
  end

  defp write_all(site, event) do
    with {:ok, new} <- write(site, event) do
      Modules.sync(new, event)
      {:ok, new}
    end
  end

  defp write(site, event) do
    save(site, changes(site, event), fn old, new ->
      if kind = webhook_kind(old, new) do
        amount = if is_map_key(@plans, new.license_plan), do: amount(new.license_plan)
        %{kind: kind, source: "stripe", amount_cents: amount}
      end
    end)
  end

  defp changes(%{license_subscription_id: current} = site, %{subscription_id: id} = event) do
    cond do
      not license_line?(event) and current != nil and current == id ->
        detached(site, event)

      not license_line?(event) ->
        [payment_customer_id: event.customer_id]

      # The end of an old subscription says nothing about a newer one.
      event.type == :canceled and current != nil and current != id ->
        []

      true ->
        license_changes(site, event)
    end
  end

  defp license_changes(site, event) do
    [
      license_status: status_for(event),
      license_expires_at: event.expires_at,
      license_plan: event.plan || site.license_plan,
      license_subscription_id: if(event.type == :active, do: event.subscription_id),
      payment_customer_id: event.customer_id,
      payment_subscription_id: event.subscription_id
    ]
  end

  # The license's line is gone from a subscription that goes on for the modules:
  # it was cancelled, and lasts until the period that was paid for ends.
  defp detached(site, event) do
    status = if site.license_status == "past_due", do: "canceled", else: "canceling"

    [
      license_status: status,
      license_subscription_id: nil,
      payment_customer_id: event.customer_id
    ]
  end

  # Whatever isn't a module is the license: subscriptions from before modules
  # have a product with a random id, or no lines at all in the event.
  defp license_line?(event) do
    case event[:items] || [] do
      [] -> true
      items -> Enum.any?(items, &(Modules.key_for_product(&1.product) == :error))
    end
  end

  # Updates the site and, when its license state actually moved, appends the
  # `license_events` row `event_fun` describes — in one transaction so state
  # and history can't diverge. Unchanged state (a redelivery) writes nothing.
  defp save(site, changes, event_fun) do
    Repo.transact(fn ->
      with {:ok, new} <- site |> Ecto.Changeset.change(changes) |> Repo.update() do
        if attrs = license_changed?(site, new) && event_fun.(site, new) do
          Repo.insert!(%Event{
            site_id: new.id,
            kind: attrs.kind,
            source: attrs.source,
            amount_cents: attrs.amount_cents,
            plan: new.license_plan,
            status: new.license_status,
            expires_at: new.license_expires_at,
            currency: currency(),
            occurred_at: DateTime.utc_now(:second)
          })
        end

        {:ok, new}
      end
    end)
    |> announce()
  end

  defp license_changed?(old, new) do
    old.license_status != new.license_status or old.license_plan != new.license_plan or
      old.license_expires_at != new.license_expires_at or paid?(old) != paid?(new)
  end

  defp webhook_kind(old, new) do
    status_changed? = old.license_status != new.license_status

    cond do
      status_changed? and new.license_status in ~w(canceling canceled past_due) ->
        new.license_status

      old.license_status in ~w(canceling past_due) and new.license_status == "active" and
          paid?(new) ->
        "reactivated"

      not paid?(old) and paid?(new) ->
        "started"

      paid?(old) and not paid?(new) ->
        "canceled"

      not paid?(new) ->
        nil

      old.license_plan != new.license_plan ->
        "plan_changed"

      DateTime.after?(new.license_expires_at, old.license_expires_at) ->
        "renewed"

      true ->
        nil
    end
  end

  defp announce({:ok, site} = result) do
    Realtime.settings_changed(site.id)
    result
  end

  defp announce(result), do: result

  @doc "The status a subscription event gives each of its lines."
  def status_for(%{type: :canceled}), do: "canceled"
  def status_for(%{status: "past_due"}), do: "past_due"
  def status_for(%{cancels_at_period_end: true}), do: "canceling"
  def status_for(%{type: :active}), do: "active"

  @doc """
  Extends a site's license by `months` without a provider subscription.

  Adds onto the existing expiry when the site is already paid, so gifting a
  paying customer tops them up rather than cutting them short. Calendar
  months, not 30-day blocks.
  """
  def gift(%Site{} = site, months) when is_integer(months) and months > 0 do
    base = if paid?(site), do: site.license_expires_at, else: DateTime.utc_now()

    save(
      site,
      [
        license_status: "active",
        license_plan: site.license_plan || "gift",
        license_expires_at: base |> DateTime.shift(month: months) |> DateTime.truncate(:second)
      ],
      fn _, _ -> %{kind: "gifted", source: "gift", amount_cents: 0} end
    )
  end

  @doc "True when the site has a provider customer, so the billing portal can open."
  def billable?(%Site{payment_customer_id: id}), do: not is_nil(id)

  @doc "Licenses `site` until `expires_at` without touching a provider. Seeds and tests."
  def grant(%Site{} = site, plan \\ "yearly", expires_at \\ nil) do
    expires_at =
      expires_at || DateTime.utc_now() |> DateTime.add(365, :day) |> DateTime.truncate(:second)

    save(
      site,
      [license_status: "active", license_plan: plan, license_expires_at: expires_at],
      fn _, _ -> %{kind: "granted", source: "grant", amount_cents: 0} end
    )
  end

  @doc "Sites whose license lapsed before `at`. Not used in-app yet; handy from IEx."
  def expired(at \\ DateTime.utc_now()) do
    Repo.all(from s in Site, where: s.license_expires_at < ^at and is_nil(s.deleted_at))
  end

  defp symbol do
    %{"eur" => "€", "usd" => "$", "gbp" => "£"}[currency()] || String.upcase(currency()) <> " "
  end
end
