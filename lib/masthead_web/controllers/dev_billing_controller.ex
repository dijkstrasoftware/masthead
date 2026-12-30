defmodule MastheadWeb.DevBillingController do
  @moduledoc """
  The pages of `Masthead.Payments.Local`: a checkout and a billing portal that only
  pretend. Routed with `dev_routes` alone, so production doesn't have them.
  """
  use MastheadWeb, :controller

  alias Masthead.{Billing, Licenses, Modules, Sites}
  alias Masthead.Payments.Local

  @actions [
    {"cancel", "Cancel everything at the end of the period"},
    {"resume", "Resume the subscription"},
    {"fail", "Make a payment fail"},
    {"pay", "Pay after all"},
    {"renew", "Renew for another period"},
    {"end", "End the subscription now"}
  ]

  def checkout(conn, params) do
    amount = params["amount"] |> String.to_integer() |> Licenses.format()

    page(conn, "Test checkout", """
    <p><strong>#{esc(params["product_name"])}</strong>, #{esc(amount)} #{esc(params["plan"])}</p>
    <form method="post" action="/dev/checkout">
      #{hidden(params, ~w(site_id plan product_id return_url))}
      <button>Pretend to pay</button> <a href="#{esc(params["return_url"])}">Go back</a>
    </form>
    """)
  end

  def pay(conn, params) do
    {:ok, _site} =
      params["site_id"]
      |> String.to_integer()
      |> Local.started(params["plan"], params["product_id"])
      |> Licenses.apply_event()

    redirect(conn, external: params["return_url"] <> "?checkout=success")
  end

  def portal(conn, params) do
    site = Sites.get_site!(params["site_id"])

    page(conn, "Test billing portal", """
    <ul>#{Enum.map_join(state(site), &"<li>#{esc(&1)}</li>")}</ul>
    <form method="post" action="/dev/billing">
      #{hidden(params, ~w(site_id return_url))}
      #{Enum.map_join(@actions, fn {name, label} -> ~s(<p><button name="what" value="#{name}">#{label}</button></p>) end)}
    </form>
    <a href="#{esc(params["return_url"])}">Go back</a>
    """)
  end

  def act(conn, params) do
    params["site_id"] |> Sites.get_site!() |> Local.simulate(params["what"])

    redirect(conn,
      to: "/dev/billing?" <> URI.encode_query(Map.take(params, ~w(site_id return_url)))
    )
  end

  defp state(site) do
    modules =
      for row <- Modules.list(site), do: "#{row.module}: #{row.status}, until #{row.expires_at}"

    subscription = "Subscription: #{Billing.subscription_id(site) || "none"}"
    [subscription, "license: #{site.license_status}, until #{site.license_expires_at}" | modules]
  end

  defp hidden(params, names) do
    fields = Enum.map(names, &{&1, params[&1]}) ++ [{"_csrf_token", get_csrf_token()}]

    Enum.map_join(fields, fn {name, value} ->
      ~s(<input type="hidden" name="#{name}" value="#{esc(value)}">)
    end)
  end

  defp page(conn, title, body) do
    html(conn, """
    <!doctype html><meta charset="utf-8"><title>#{title}</title>
    <body style="font:16px/1.6 system-ui;max-width:34rem;margin:4rem auto;padding:0 1rem">
    <h1>#{title}</h1><p>This only exists on your own machine. No money moves.</p>#{body}
    """)
  end

  defp esc(value), do: value |> to_string() |> Plug.HTML.html_escape()
end
