defmodule Masthead.Shop do
  @moduledoc """
  The Ecommerce module's settings: the account payments go to, and how orders reach
  customers. Orders themselves are in `Masthead.Orders`, products in
  `Masthead.Products`.

  Every shop has a Stripe account of its own and is the seller. Masthead asks for
  payments on its behalf, and never holds the money.

  This module is also the behaviour for the payment provider, and calls the one
  configured: `Masthead.Shop.Stripe`, or `Masthead.Shop.Local` on your own machine.
  """
  alias Masthead.{Content, Modules}
  alias Masthead.Products.Product
  alias Masthead.Sites.Site

  @typedoc "How a checkout stands. `customer` has string keys, and only comes with `:paid`."
  @type checkout :: %{
          required(:status) => :open | :processing | :paid | :failed,
          optional(:payment_id) => String.t(),
          optional(:customer) => map()
        }

  @type event ::
          {:checkout, account :: String.t(), order_token :: String.t(), checkout()}
          | {:refunded, account :: String.t(), payment_id :: String.t(), cents :: integer()}

  @callback create_account(map()) :: {:ok, String.t()} | {:error, String.t()}
  @callback account_url(String.t(), String.t()) :: {:ok, String.t()} | {:error, String.t()}
  @callback account_ready?(String.t()) :: {:ok, boolean()} | {:error, String.t()}
  @callback create_checkout(map()) ::
              {:ok, %{id: String.t(), url: String.t()}} | {:error, String.t()}
  @callback fetch_checkout(map()) :: {:ok, checkout()} | {:error, String.t()}
  @callback expire_checkout(map()) :: :ok | {:error, String.t()}
  @callback refund(map()) :: :ok | {:error, String.t()}
  @callback parse_event(binary(), [{String.t(), String.t()}]) ::
              {:ok, event()} | :ignore | {:error, String.t()}

  def provider, do: Application.get_env(:masthead, :shop_payments, Masthead.Shop.Stripe)

  # ---- settings ----

  @defaults %{
    "email" => "",
    "terms_page" => nil,
    "pickup" => true,
    "pickup_info" => "",
    "shipping" => false,
    "shipping_cents" => 0,
    "countries" => ["NL"],
    "account_id" => nil,
    "account_ready" => false
  }
  # Not the account: that is a person's decision, made with Stripe.
  @editable ~w(email terms_page pickup pickup_info shipping shipping_price countries)

  @country_names %{
    "AT" => "Austria",
    "BE" => "Belgium",
    "BG" => "Bulgaria",
    "CH" => "Switzerland",
    "CY" => "Cyprus",
    "CZ" => "Czechia",
    "DE" => "Germany",
    "DK" => "Denmark",
    "EE" => "Estonia",
    "ES" => "Spain",
    "FI" => "Finland",
    "FR" => "France",
    "GB" => "United Kingdom",
    "GR" => "Greece",
    "HR" => "Croatia",
    "HU" => "Hungary",
    "IE" => "Ireland",
    "IS" => "Iceland",
    "IT" => "Italy",
    "LI" => "Liechtenstein",
    "LT" => "Lithuania",
    "LU" => "Luxembourg",
    "LV" => "Latvia",
    "MT" => "Malta",
    "NL" => "Netherlands",
    "NO" => "Norway",
    "PL" => "Poland",
    "PT" => "Portugal",
    "RO" => "Romania",
    "SE" => "Sweden",
    "SI" => "Slovenia",
    "SK" => "Slovakia",
    "US" => "United States"
  }
  @countries @country_names |> Map.keys() |> Enum.sort_by(&@country_names[&1])
  @max_shipping 100_000

  @doc "The codes of the countries a shop can ship to, by name."
  def countries, do: @countries
  def country_name(code), do: Map.get(@country_names, code, code)

  def settings(%Site{} = site) do
    case Modules.fetch(site, "ecommerce") do
      nil -> @defaults
      row -> Map.merge(@defaults, row.settings)
    end
  end

  @doc """
  Changes the settings given, with string keys. `shipping_price` is an amount as people
  type it. `{:error, errors}` has a message per setting, and then nothing is changed.
  """
  def update_settings(%Site{} = site, params) do
    checked = for {key, value} <- Map.take(params, @editable), do: check(site, key, value)
    errors = for {:error, key, message} <- checked, into: %{}, do: {key, message}

    if errors == %{},
      do:
        Modules.put_settings(
          site,
          "ecommerce",
          for({:ok, k, v} <- checked, into: %{}, do: {k, v})
        ),
      else: {:error, errors}
  end

  defp check(_site, "email", email) do
    email = email |> to_string() |> String.trim()

    if email == "" or email =~ ~r/^[^\s@<>,;]+@[^\s@<>,;]+\.[^\s@<>,;]+$/,
      do: {:ok, "email", email},
      else: {:error, "email", "This doesn't look like an email address."}
  end

  defp check(_site, "terms_page", slug) when slug in [nil, ""], do: {:ok, "terms_page", nil}

  defp check(site, "terms_page", slug) do
    if is_binary(slug) and Content.get_published_page_by_slug(site.id, slug),
      do: {:ok, "terms_page", slug},
      else: {:error, "terms_page", "There is no such published page."}
  end

  defp check(_site, key, on?) when key in ~w(pickup shipping) and is_boolean(on?),
    do: {:ok, key, on?}

  defp check(_site, key, _value) when key in ~w(pickup shipping),
    do: {:error, key, "Must be true or false."}

  defp check(_site, "pickup_info", text) when is_binary(text),
    do: {:ok, "pickup_info", text |> String.trim() |> String.slice(0, 500)}

  defp check(_site, "pickup_info", _value), do: {:error, "pickup_info", "Must be text."}

  defp check(_site, "shipping_price", price) do
    case Product.parse_price(price) do
      {:ok, nil} -> {:ok, "shipping_cents", 0}
      {:ok, cents} when cents <= @max_shipping -> {:ok, "shipping_cents", cents}
      _invalid -> {:error, "shipping_price", "Should look like 4.95."}
    end
  end

  defp check(_site, "countries", codes) do
    if is_list(codes) and Enum.all?(codes, &(&1 in @countries)),
      do: {:ok, "countries", codes |> Enum.uniq() |> Enum.sort()},
      else: {:error, "countries", "Must be a list of: #{Enum.join(@countries, ", ")}."}
  end

  # ---- being open ----

  @doc "Whether customers can order on `site` right now."
  def open?(%Site{} = site), do: Modules.on?(site, "ecommerce") and missing(settings(site)) == []

  @doc "What still has to be done before the shop opens, as sentences."
  def missing(settings) do
    [
      {settings["account_ready"], "Connect a Stripe account to receive payments."},
      {settings["email"] != "", "Set an email address customers can reach you at."},
      {deliveries(settings) != [], "Turn on pickup, or shipping to at least one country."}
    ]
    |> Enum.reject(&elem(&1, 0))
    |> Enum.map(&elem(&1, 1))
  end

  @doc "The ways an order can reach a customer: `pickup`, `shipping` or both."
  def deliveries(settings) do
    pickup = if settings["pickup"], do: ["pickup"], else: []
    shipping = if settings["shipping"] and settings["countries"] != [], do: ["shipping"], else: []
    pickup ++ shipping
  end

  def shipping_cents(settings, "shipping"), do: settings["shipping_cents"]
  def shipping_cents(_settings, _pickup), do: 0

  # ---- the account payments go to ----

  @doc """
  Where to send the owner to open a Stripe account, or finish opening it. They come
  back to `return_url`.
  """
  def connect_url(%Site{} = site, return_url) do
    with {:ok, account_id} <- account(site, settings(site)["account_id"]),
         do: provider().account_url(account_id, return_url)
  end

  defp account(site, nil) do
    params = %{site_id: site.id, name: site.name, url: Masthead.Sites.public_url(site)}

    with {:ok, id} <- provider().create_account(params),
         {:ok, _row} <- Modules.put_settings(site, "ecommerce", %{"account_id" => id}),
         do: {:ok, id}
  end

  defp account(_site, id), do: {:ok, id}

  @doc "Asks whether the account can take payments by now, and remembers the answer."
  def refresh_account(%Site{} = site), do: refresh_account(site, settings(site)["account_id"])

  defp refresh_account(_site, nil), do: :ok

  defp refresh_account(site, id) do
    with {:ok, ready?} <- provider().account_ready?(id),
         {:ok, _row} <- Modules.put_settings(site, "ecommerce", %{"account_ready" => ready?}),
         do: :ok
  end

  @doc "Lets go of the account, to connect another. Payments already made stay there."
  def disconnect(%Site{} = site),
    do: Modules.put_settings(site, "ecommerce", %{"account_id" => nil, "account_ready" => false})
end
