defmodule Masthead.BillingTest do
  # The pretend provider keeps a subscription the way Stripe does, so these
  # tests go through whole purchases rather than single events.
  use Masthead.DataCase

  import Ecto.Query

  alias Masthead.{Accounts, Billing, Licenses, Modules, Repo, Sites}
  alias Masthead.Modules.Event
  alias Masthead.Payments.Local

  @back "http://localhost/back"
  @paid {:ok, @back <> "?checkout=success"}

  setup do
    Masthead.Themes.Seed.run()
    Application.put_env(:masthead, :payments, Local)
    System.put_env("FEATURES", "modules")

    on_exit(fn ->
      Application.put_env(:masthead, :payments, Masthead.Payments.Stub)
      System.delete_env("FEATURES")
    end)

    n = System.unique_integer([:positive])

    {:ok, user} =
      Accounts.register_user(%{"email" => "bill-#{n}@example.com", "password" => "password1234"})

    {:ok, site} = Sites.create_site(%{"slug" => "bill#{n}", "name" => "Bakery"}, user)
    %{site: site}
  end

  # Goes through the checkout page as a visitor would.
  defp pay(site, key, plan) do
    {:ok, url} = Billing.buy(site, key, plan, @back)
    %{"plan" => plan} = query = url |> URI.parse() |> Map.get(:query) |> URI.decode_query()
    product = query["product_id"]
    {:ok, site} = site.id |> Local.started(plan, product) |> Licenses.apply_event()
    site
  end

  defp fresh(site), do: Sites.get_site!(site.id)
  defp row(site, key), do: Modules.fetch(site, key)

  defp kinds(site, key) do
    Repo.all(
      from e in Event,
        where: e.site_id == ^site.id and e.module == ^key,
        order_by: e.id,
        select: e.kind
    )
  end

  defp expire(site, key) do
    past = DateTime.add(DateTime.utc_now(:second), -1, :day)
    site |> row(key) |> Ecto.Changeset.change(expires_at: past) |> Repo.update!()
  end

  test "a free site buys a module without a license", %{site: site} do
    assert {:ok, "http://localhost/dev/checkout?" <> _} =
             Billing.buy(site, "products", "monthly", @back)

    refute Modules.on?(site, "products")

    site = pay(site, "products", "monthly")
    assert Modules.on?(site, "products")
    refute Licenses.paid?(fresh(site))
    assert Billing.current_plan(site) == "monthly"
    assert kinds(site, "products") == ["started"]
  end

  test "the license joins a module's subscription, and the other way around", %{site: site} do
    site = pay(site, "products", "yearly")
    id = Billing.subscription_id(site)

    assert Billing.buy(site, "license", "yearly", @back) == @paid
    site = fresh(site)
    assert Licenses.paid?(site)
    assert site.license_subscription_id == id
    assert Modules.on?(site, "products")
    assert Licenses.plans_for(site) |> Enum.map(&elem(&1, 0)) == ["yearly"]
  end

  test "another period than the subscription's is refused", %{site: site} do
    site = pay(site, "license", "monthly")
    assert {:error, message} = Billing.buy(site, "products", "yearly", @back)
    assert message =~ "billed monthly"
    refute Modules.on?(site, "products")
  end

  test "a cancelled module works until its end, and then its row stays", %{site: site} do
    site = pay(site, "license", "monthly")
    assert Billing.buy(site, "products", "monthly", @back) == @paid
    {:ok, site} = Billing.cancel(site, "products")

    assert %{status: "canceling", subscription_id: nil} = row(site, "products")
    assert Modules.on?(site, "products")
    # The license isn't touched.
    assert site.license_status == "active"
    assert {:error, _already} = Billing.cancel(site, "products")

    expire(site, "products")
    refute Modules.on?(site, "products")
    assert row(site, "products")
  end

  test "taking back a cancellation is free, also for the last line", %{site: site} do
    site = pay(site, "products", "monthly")
    {:ok, site} = Billing.cancel(site, "products")
    assert %{status: "canceling", subscription_id: "local_" <> _} = row(site, "products")

    assert Billing.buy(site, "products", "monthly", @back) == @paid
    assert row(site, "products").status == "active"
    assert kinds(site, "products") == ["started", "canceling", "reactivated"]
  end

  test "taking back one of two cancelled lines leaves the other cancelled", %{site: site} do
    site = pay(site, "license", "monthly")
    Billing.buy(site, "products", "monthly", @back)
    {:ok, site} = Billing.cancel(site, "products")
    {:ok, site} = Billing.cancel(site, "license")

    assert Billing.buy(site, "products", "monthly", @back) == @paid
    site = fresh(site)
    assert row(site, "products").status == "active"
    assert site.license_status == "canceling"
    assert site.license_subscription_id == nil
    assert Licenses.paid?(site)
  end

  test "a failed payment stops everything on the subscription", %{site: site} do
    site = pay(site, "license", "monthly")
    Billing.buy(site, "products", "monthly", @back)
    {:ok, site} = Local.simulate(fresh(site), "fail")

    refute Licenses.paid?(site)
    refute Modules.on?(site, "products")
    assert {:error, message} = Billing.buy(site, "products", "monthly", @back)
    assert message =~ "payment failed"

    {:ok, site} = Local.simulate(site, "pay")
    assert Licenses.paid?(site) and Modules.on?(site, "products")
    assert "reactivated" in kinds(site, "products")
  end

  test "nothing new joins a subscription that is set to end", %{site: site} do
    site = pay(site, "license", "monthly")
    {:ok, site} = Local.simulate(site, "cancel")
    assert {:error, message} = Billing.buy(site, "products", "monthly", @back)
    assert message =~ "set to end"
  end

  test "after the end of a subscription, buying starts a new one", %{site: site} do
    site = pay(site, "products", "monthly")
    {:ok, site} = Local.simulate(site, "end")
    refute Modules.on?(site, "products")

    assert {:ok, "http://localhost/dev/checkout" <> _} =
             Billing.buy(site, "products", "yearly", @back)
  end

  test "a module's subscription leaves a gifted license alone", %{site: site} do
    {:ok, site} = Licenses.gift(site, 3)
    site = pay(site, "products", "monthly")
    {:ok, site} = Local.simulate(site, "end")
    assert Licenses.paid?(site)
    assert site.license_status == "active"
  end

  test "a late end of an old subscription doesn't stop a newer one", %{site: site} do
    old = Local.started(site.id, "monthly", Modules.product_id("products"))
    {:ok, _site} = Licenses.apply_event(old)
    {:ok, _site} = Licenses.apply_event(%{old | type: :canceled})
    pay(site, "products", "monthly")
    {:ok, site} = Licenses.apply_event(%{old | type: :canceled})
    assert Modules.on?(site, "products")
  end

  test "a repeated event changes and records nothing", %{site: site} do
    event = Local.started(site.id, "monthly", Modules.product_id("products"))
    {:ok, _site} = Licenses.apply_event(event)
    {:ok, site} = Licenses.apply_event(event)
    assert kinds(site, "products") == ["started"]
  end

  test "free, unfinished and unknown modules can't be bought", %{site: site} do
    for key <- ~w(forms ecommerce bookings nonsense) do
      assert {:error, _} = Billing.buy(site, key, "monthly", @back)
    end

    assert {:error, _} = Billing.buy(site, "products", "weekly", @back)
    System.delete_env("FEATURES")
    assert {:error, _} = Billing.buy(site, "products", "monthly", @back)
  end

  test "with the feature off, what was bought is off too", %{site: site} do
    site = pay(site, "products", "monthly")
    System.delete_env("FEATURES")
    refute Modules.on?(site, "products")
    assert Modules.list_on(site) == []
  end

  test "members are told by email", %{site: site} do
    pay(site, "products", "monthly")

    subjects =
      Repo.all(from j in Oban.Job, where: j.queue == "mailers", select: j.args["subject"])

    assert ~s(Products was added to "Bakery") in subjects
  end

  test "a grant needs no payment and no subscription", %{site: site} do
    Modules.gift(site, "products", 2)
    assert Modules.on?(site, "products")
    assert Billing.subscription_id(site) == nil
  end

  test "Ecommerce takes the place of Products on the bill", %{site: site} do
    System.put_env("FEATURES", "modules,ecommerce")
    site = pay(site, "products", "monthly")
    assert Billing.buy(site, "ecommerce", "monthly", @back) == @paid

    assert %{status: "canceled", subscription_id: nil} = row(site, "products")
    assert row(site, "ecommerce").status == "active"
    assert Modules.on?(site, "products")
    assert Enum.map(Modules.list_on(site), & &1.key) == ["products", "ecommerce"]

    assert {:error, message} = Billing.buy(site, "products", "monthly", @back)
    assert message =~ "already"

    {:ok, site} = Billing.cancel(site, "ecommerce")
    assert Modules.on?(site, "products")
    expire(site, "ecommerce")
    refute Modules.on?(site, "products")
  end
end
