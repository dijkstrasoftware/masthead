defmodule Masthead.Payments.StripeApi do
  @moduledoc """
  Talking to Stripe, for `Masthead.Payments.Stripe` (what sites pay Masthead) and
  `Masthead.Shop.Stripe` (what customers pay a site): requests, over the app's only
  HTTP client, and the signature of a webhook.
  """

  @tolerance 300
  # The v2 endpoints need a version named; v1 follows the account's own.
  @v2_version "2026-12-16.endive"

  def get(path, opts \\ []), do: call(:get, path, "", opts)
  def post(path, params, opts \\ []), do: call(:post, path, URI.encode_query(params), opts)

  @doc "For `/v2/…`, which speaks JSON."
  def get_v2(path), do: call(:get, path, "", version: @v2_version)

  def post_v2(path, params, opts \\ []),
    do: call(:post, path, Jason.encode!(params), [version: @v2_version, json: true] ++ opts)

  # `account` acts as a connected account; `once` makes a repeat harmless.
  defp call(method, path, body, opts) do
    with {:ok, key} <- env("STRIPE_SECRET_KEY") do
      type = if opts[:json], do: "application/json", else: "application/x-www-form-urlencoded"

      headers =
        [{"Authorization", "Bearer " <> key}, {"Content-Type", type}] ++
          for {option, name} <- [
                account: "Stripe-Account",
                once: "Idempotency-Key",
                version: "Stripe-Version"
              ],
              value = opts[option],
              do: {name, value}

      request(method, base() <> versioned(path), headers, body)
    end
  end

  defp versioned("/v2/" <> _ = path), do: path
  defp versioned(path), do: "/v1" <> path

  # Tests point this at a fake Stripe.
  defp base, do: Application.get_env(:masthead, :stripe_api, "https://api.stripe.com")

  defp request(method, url, headers, body) do
    case :hackney.request(method, url, headers, body, [:with_body, recv_timeout: 15_000]) do
      {:ok, status, _headers, resp} when status in 200..299 -> Jason.decode(resp)
      {:ok, _status, _headers, resp} -> {:error, error_message(resp)}
      {:error, reason} -> {:error, "could not reach the payment provider: #{inspect(reason)}"}
    end
  end

  defp error_message(resp) do
    case Jason.decode(resp) do
      {:ok, %{"error" => %{"message" => message}}} -> message
      _ -> "the payment provider rejected the request"
    end
  end

  # ---- webhooks ----

  @doc """
  The JSON of a webhook, if it was signed with the secret in `secret_name`.

  A `Stripe-Signature` header carries more than one `v1=` while a signing secret is
  being rotated, so any one of them matching is enough.
  """
  def verified(raw_body, headers, secret_name) do
    with {:ok, secret} <- env(secret_name),
         {:ok, timestamp, signatures} <- split_signature(headers),
         :ok <- check_freshness(timestamp),
         :ok <- check_mac(secret, timestamp, raw_body, signatures),
         do: Jason.decode(raw_body)
  end

  defp split_signature(headers) do
    parts =
      for {"stripe-signature", value} <- headers,
          pair <- String.split(value, ","),
          [key, part] <- [String.split(String.trim(pair), "=", parts: 2)],
          do: {key, part}

    case {List.keyfind(parts, "t", 0), for({"v1", part} <- parts, do: part)} do
      {{"t", timestamp}, [_ | _] = signatures} -> {:ok, timestamp, signatures}
      _ -> {:error, "missing or malformed signature header"}
    end
  end

  defp check_freshness(timestamp) do
    case Integer.parse(timestamp) do
      {sent, ""} -> within_tolerance(sent)
      _ -> {:error, "malformed webhook timestamp"}
    end
  end

  defp within_tolerance(sent) do
    if abs(sent - System.system_time(:second)) <= @tolerance,
      do: :ok,
      else: {:error, "webhook timestamp outside the tolerance window"}
  end

  defp check_mac(secret, timestamp, raw_body, signatures) do
    expected =
      :hmac
      |> :crypto.mac(:sha256, secret, timestamp <> "." <> raw_body)
      |> Base.encode16(case: :lower)

    if Enum.any?(signatures, &Plug.Crypto.secure_compare(&1, expected)),
      do: :ok,
      else: {:error, "invalid webhook signature"}
  end

  defp env(name) do
    case System.get_env(name) do
      value when is_binary(value) and value != "" -> {:ok, value}
      _ -> {:error, "billing is not configured"}
    end
  end
end
