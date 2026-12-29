defmodule MastheadWeb.CliAuthorizeController do
  @moduledoc """
  Where `masthead login` sends the browser: the signed-in person says whether the
  CLI on their computer may work as them. On yes it gets a one-time code, which it
  trades for a login at `POST /api/cli/v1/login`.

  The request names only a port, never an address, so the code can go nowhere but
  this computer's own loopback; and PKCE makes it useless to another program there.
  """
  use MastheadWeb, :controller

  alias Masthead.Accounts

  def new(conn, params) do
    case request(params) do
      {:ok, request} -> render(conn, :new, request: request)
      :error -> conn |> put_status(:bad_request) |> render(:invalid)
    end
  end

  def create(conn, params) do
    case request(params) do
      {:ok, request} ->
        redirect(conn, external: callback(request, answer(conn, request, params["decision"])))

      :error ->
        conn |> put_status(:bad_request) |> render(:invalid)
    end
  end

  defp answer(conn, request, "allow"),
    do: %{code: Accounts.create_cli_code(conn.assigns.current_user, request.code_challenge)}

  defp answer(_conn, _request, _decision), do: %{error: "access_denied"}

  defp callback(request, answer) do
    "http://127.0.0.1:#{request.port}/callback?" <>
      URI.encode_query(Map.put(answer, :state, request.state))
  end

  # The challenge is a base64url SHA-256; the state is whatever the CLI made up.
  defp request(%{"port" => port, "state" => state, "code_challenge" => challenge} = params)
       when is_binary(port) and is_binary(state) and is_binary(challenge) do
    with {port, ""} when port in 1..65_535 <- Integer.parse(port),
         true <- state =~ ~r/\A[A-Za-z0-9_-]{16,128}\z/,
         true <- challenge =~ ~r/\A[A-Za-z0-9_-]{43}\z/ do
      {:ok, %{port: port, state: state, code_challenge: challenge, device: device(params)}}
    else
      _ -> :error
    end
  end

  defp request(_params), do: :error

  defp device(%{"device" => device}) when is_binary(device), do: String.slice(device, 0, 80)
  defp device(_params), do: ""
end
