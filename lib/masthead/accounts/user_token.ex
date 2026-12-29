defmodule Masthead.Accounts.UserToken do
  @moduledoc """
  Hashed tokens: single-use ones for account email flows, and the logins of
  the Masthead CLI.

  The raw token is random 32 bytes, URL-safe-Base64 encoded, and only
  ever appears in the email link. What's stored is its SHA-256 hash, so
  a leaked database row can't be replayed as a valid link.

  Contexts and validity windows:
    * `"confirm"`        — 30 days (matches the unconfirmed-account window)
    * `"reset_password"` — 1 day
    * `"cli_code"`       — 5 minutes, single use: what the browser hands the
      CLI, worthless without the PKCE verifier only that CLI holds
    * `"cli"`            — 90 days from its last use: a CLI login (`mhc_…`)
  """
  use Ecto.Schema

  import Ecto.Query

  alias Masthead.Accounts.UserToken

  @hash_algorithm :sha256
  @rand_size 32

  @confirm_validity_days 30
  @reset_password_validity_days 1
  @cli_code_validity_minutes 5
  @cli_validity_days 90
  @cli_prefix "mhc_"

  schema "users_tokens" do
    field :token, :binary
    field :context, :string
    field :sent_to, :string
    field :code_challenge, :string
    field :device, :string
    field :last_used_at, :utc_datetime
    belongs_to :user, Masthead.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @doc """
  Builds a token tied to `user` for `context`. Returns
  `{raw_token, %UserToken{}}` — email the raw token, persist the struct.
  """
  def build_email_token(user, context)
      when context in ["confirm", "reset_password"] do
    raw = :crypto.strong_rand_bytes(@rand_size)
    hashed = :crypto.hash(@hash_algorithm, raw)

    {Base.url_encode64(raw, padding: false),
     %UserToken{
       token: hashed,
       context: context,
       sent_to: user.email,
       user_id: user.id
     }}
  end

  @doc """
  Query returning the user for a still-valid raw token in `context`,
  or no rows if the token is unknown, wrong-context, or expired.
  """
  def verify_email_token_query(raw_token, context) do
    case Base.url_decode64(raw_token, padding: false) do
      {:ok, decoded} ->
        hashed = :crypto.hash(@hash_algorithm, decoded)
        days = validity_days(context)

        query =
          from token in by_token_and_context_query(hashed, context),
            join: user in assoc(token, :user),
            where: token.inserted_at > ago(^days, "day"),
            select: user

        {:ok, query}

      :error ->
        :error
    end
  end

  @doc "Builds the one-time code the browser hands the CLI, bound to its PKCE challenge."
  def build_cli_code(user, code_challenge) do
    {raw, hashed} = random_token()

    {raw,
     %UserToken{
       token: hashed,
       context: "cli_code",
       code_challenge: code_challenge,
       user_id: user.id
     }}
  end

  @doc "Builds a CLI login for `user` on the computer called `device`."
  def build_cli_token(user, device) do
    {raw, hashed} = random_token()

    {@cli_prefix <> raw,
     %UserToken{
       token: hashed,
       context: "cli",
       device: device,
       last_used_at: DateTime.utc_now(:second),
       user_id: user.id
     }}
  end

  @doc "The unexpired row behind a raw CLI code, as a query."
  def cli_code_query(raw) do
    with_hash(raw, fn hashed ->
      from t in by_token_and_context_query(hashed, "cli_code"),
        where: t.inserted_at > ago(@cli_code_validity_minutes, "minute")
    end)
  end

  @doc "The still-valid row behind a raw CLI token, as a query."
  def cli_token_query(@cli_prefix <> raw) do
    with_hash(raw, fn hashed ->
      from t in by_token_and_context_query(hashed, "cli"),
        where: t.last_used_at > ago(@cli_validity_days, "day")
    end)
  end

  def cli_token_query(_raw), do: :error

  @doc "The user's CLI logins that still work, most recently used first."
  def cli_logins_query(user) do
    from t in UserToken,
      where: t.user_id == ^user.id and t.context == "cli",
      where: t.last_used_at > ago(@cli_validity_days, "day"),
      order_by: [desc: t.last_used_at, desc: t.id]
  end

  defp random_token do
    raw = :crypto.strong_rand_bytes(@rand_size)
    {Base.url_encode64(raw, padding: false), :crypto.hash(@hash_algorithm, raw)}
  end

  defp with_hash(raw, query_fun) do
    case Base.url_decode64(raw, padding: false) do
      {:ok, decoded} -> {:ok, query_fun.(:crypto.hash(@hash_algorithm, decoded))}
      :error -> :error
    end
  end

  @doc "All tokens for `user` in any of `contexts` (for invalidation)."
  def by_user_and_contexts_query(user, :all) do
    from t in UserToken, where: t.user_id == ^user.id
  end

  def by_user_and_contexts_query(user, contexts) when is_list(contexts) do
    from t in UserToken,
      where: t.user_id == ^user.id and t.context in ^contexts
  end

  defp by_token_and_context_query(hashed_token, context) do
    from UserToken, where: [token: ^hashed_token, context: ^context]
  end

  defp validity_days("confirm"), do: @confirm_validity_days
  defp validity_days("reset_password"), do: @reset_password_validity_days
end
