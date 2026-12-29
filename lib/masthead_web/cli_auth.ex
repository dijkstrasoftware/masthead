defmodule MastheadWeb.CliAuth do
  @moduledoc """
  Who calls the CLI's API (`MastheadWeb.CliController`): the account the
  `Authorization: Bearer mhc_…` token is for, as `current_user`.

  The CLI says to log in again on a 401. A suspended account (never confirmed its
  email) gets a 403, as the web admin pins it to the verify screen.
  """
  import Plug.Conn

  alias Masthead.Accounts
  alias Masthead.Accounts.User

  def init(opts), do: opts

  def call(conn, _opts) do
    with ["Bearer " <> token] <- get_req_header(conn, "authorization"),
         %User{} = user <- Accounts.get_user_by_cli_token(token) do
      if User.suspended?(user) do
        refuse(
          conn,
          :forbidden,
          "This account is suspended until its email address is confirmed: open #{MastheadWeb.Endpoint.url()}/verify in a browser."
        )
      else
        conn |> assign(:current_user, user) |> assign(:cli_token, token)
      end
    else
      _ ->
        conn
        |> put_resp_header("www-authenticate", ~s(Bearer realm="Masthead"))
        |> refuse(:unauthorized, "Not logged in: run masthead login.")
    end
  end

  defp refuse(conn, status, message) do
    conn
    |> put_status(status)
    |> Phoenix.Controller.json(%{error: message})
    |> halt()
  end
end
