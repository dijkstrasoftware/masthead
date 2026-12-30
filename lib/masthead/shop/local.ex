defmodule Masthead.Shop.Local do
  @moduledoc """
  Shop payments that only pretend, for your own machine: the pages are in
  `MastheadWeb.DevShopController`, and no money moves.

  It keeps no state. Pretending to pay settles the order at once, so an order that is
  asked about still has to be paid.
  """
  @behaviour Masthead.Shop

  @impl true
  def create_account(params), do: {:ok, "local_#{params.site_id}"}

  @impl true
  def account_url(_account_id, return_url), do: {:ok, return_url}

  @impl true
  def account_ready?(_account_id), do: {:ok, true}

  @impl true
  def create_checkout(order) do
    url = MastheadWeb.Endpoint.url() <> "/dev/shop-checkout/" <> order.token
    {:ok, %{id: "local_" <> order.token, url: url}}
  end

  @impl true
  def fetch_checkout(order) do
    age = DateTime.diff(DateTime.utc_now(), order.inserted_at, :minute)
    {:ok, %{status: if(age < 30, do: :open, else: :failed)}}
  end

  @impl true
  def expire_checkout(_order), do: :ok

  @impl true
  def refund(_order), do: :ok

  @impl true
  def parse_event(_body, _headers), do: :ignore
end
