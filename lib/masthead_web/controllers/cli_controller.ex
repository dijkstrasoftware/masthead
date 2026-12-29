defmodule MastheadWeb.CliController do
  @moduledoc """
  The API the Masthead CLI calls (docs/cli.md), as the account its token is for
  (`MastheadWeb.CliAuth`): that account's sites, making one, the tools of
  `Masthead.CLI.Tools`, and the two things that are files, a theme and an upload.

  A platform admin can open any site in the admin, but not here: a token, and the
  agent holding it, only reach the sites its account is a member of.

  Every refusal is `{"error": "…"}`, for the person or agent at the CLI to read.
  """
  use MastheadWeb, :controller

  require Logger

  alias Masthead.{Accounts, Growth, Sites, Themes, Uploads}
  alias Masthead.CLI.{Instructions, Tools}
  alias Masthead.Themes.Package

  plug :load_site when action in [:instructions, :call_tool, :push_theme, :pull_theme, :upload]

  # ---- the login ----

  def login(conn, params) do
    case Accounts.log_in_cli(params["code"], params["verifier"], params["device"]) do
      {:ok, token, user} ->
        {:ok, _} = Accounts.record_login(user)
        json(conn, %{token: token, email: user.email})

      :error ->
        fail(
          conn,
          :bad_request,
          "That login ran out or was used already: run masthead login again."
        )
    end
  end

  def me(conn, _params) do
    user = conn.assigns.current_user
    json(conn, %{email: user.email, name: user.display_name})
  end

  def logout(conn, _params) do
    :ok = Accounts.delete_cli_token(conn.assigns.cli_token)
    send_resp(conn, 204, "")
  end

  # ---- sites ----

  def sites(conn, _params) do
    json(conn, Enum.map(Sites.list_sites_for_user(conn.assigns.current_user.id), &site_json/1))
  end

  def create_site(conn, params) do
    user = conn.assigns.current_user

    attrs =
      params
      |> Map.take(~w(slug name title description))
      |> Map.put_new("title", params["name"])

    case Sites.create_site(attrs, user) do
      {:ok, site} ->
        Growth.touch(user.id)
        conn |> put_status(:created) |> json(site_json(site))

      {:error, changeset} ->
        fail(conn, :unprocessable_entity, Tools.changeset_error(changeset))
    end
  end

  defp site_json(site) do
    %{
      slug: site.slug,
      name: site.name,
      url: Sites.public_url(site),
      online: is_nil(site.disabled_at)
    }
  end

  # ---- working on one ----

  def tools(conn, _params), do: json(conn, Tools.definitions())

  def instructions(conn, _params) do
    conn
    |> put_resp_content_type("text/markdown")
    |> send_resp(200, Instructions.text(conn.assigns.site, conn.assigns.current_user))
  end

  # Not `call/2`: that is the controller's own, as a plug.
  def call_tool(conn, %{"tool" => tool} = params) when is_binary(tool) do
    input = Map.get(params, "input") || %{}

    with true <- is_map(input) || {:error, "The input is a JSON object."},
         {:ok, answer} <- Tools.call(conn.assigns.site, conn.assigns.current_user, tool, input) do
      # change_address moves the site: the CLI follows it there.
      site = Masthead.Repo.reload!(conn.assigns.site)
      json(conn, %{result: answer, site: site.slug})
    else
      {:error, why} -> fail(conn, :unprocessable_entity, why)
    end
  end

  def call_tool(conn, _params), do: fail(conn, :unprocessable_entity, "Give the tool to call.")

  # ---- files ----

  @doc """
  Installs a theme package as the account's own theme, or updates it when the version
  is newer, and puts it on the site; `activate=false` only installs it there.
  """
  def push_theme(conn, %{"theme" => %Plug.Upload{path: path}} = params) do
    %{site: site, current_user: user} = conn.assigns

    with {:ok, theme} <- Package.install(path, user.id),
         {:ok, answer} <- place_theme(site, theme, params["activate"] != "false") do
      Growth.touch(user.id)
      json(conn, %{result: answer})
    else
      {:error, why} when is_binary(why) -> fail(conn, :unprocessable_entity, why)
      {:error, reason} -> fail(conn, :unprocessable_entity, Package.format_error(reason))
    end
  end

  def push_theme(conn, _params),
    do: fail(conn, :unprocessable_entity, "Send the theme's zip as the file \"theme\".")

  defp place_theme(site, theme, true), do: Tools.activate_theme(site, theme)

  defp place_theme(site, theme, false) do
    with {:ok, _install} <- Themes.install_theme(site, theme) do
      {:ok,
       %{
         id: theme.id,
         slug: theme.slug,
         name: theme.name,
         version: theme.version,
         in_use: theme.id == site.theme_id
       }}
    end
  end

  @doc """
  The zip of a theme: the site's own, or the one `theme` names. Only its author gets
  it: using someone's theme doesn't give away its source.
  """
  def pull_theme(conn, params) do
    %{site: site, current_user: user} = conn.assigns

    with {:ok, theme} <- Tools.find_theme(site, user, params["theme"] || site.theme_id),
         :ok <- check_author(theme, user),
         {:ok, filename, zip} <- Themes.package_theme(theme) do
      send_download(conn, {:binary, zip}, filename: filename, content_type: "application/zip")
    else
      {:error, why} when is_binary(why) ->
        fail(conn, :unprocessable_entity, why)

      {:error, reason} ->
        Logger.error("could not package a theme for the CLI: #{inspect(reason)}")
        fail(conn, :bad_gateway, "The theme's files could not be read; try again.")
    end
  end

  defp check_author(%{owner_id: id}, %{id: id}), do: :ok

  defp check_author(%{source: "built_in", name: name}, _user) do
    {:error, "#{name} comes with Masthead: masthead new <name> makes a theme like it."}
  end

  defp check_author(theme, _user),
    do: {:error, "#{theme.name} is someone else's theme: only its author can pull it."}

  # The type goes by the extension: what the caller says it is could be anything, and
  # the file is served under the name it came with.
  def upload(conn, %{"file" => %Plug.Upload{filename: filename, path: path}}) do
    %{site: site, current_user: user} = conn.assigns

    with true <- Uploads.allowed_filename?(filename) || {:error, :unsupported_type},
         {:ok, upload} <-
           Uploads.store_image(site, %{filename: filename, content_type: nil, path: path}) do
      Growth.touch(user.id)
      conn |> put_status(:created) |> json(%{result: Tools.upload_view(upload)})
    else
      {:error, reason} -> fail(conn, :unprocessable_entity, upload_error(reason, filename))
    end
  end

  def upload(conn, _params),
    do: fail(conn, :unprocessable_entity, "Send the file as \"file\".")

  defp upload_error(:unsupported_type, filename) do
    "#{filename}: a site can store #{Enum.join(Uploads.allowed_extensions(), ", ")} files."
  end

  defp upload_error(:storage_full, filename),
    do: "#{filename}: the site's storage is full; delete_upload makes room."

  defp upload_error(_reason, filename), do: "#{filename}: could not be stored; try again."

  # ---- shared ----

  defp load_site(conn, _opts) do
    slug = conn.params["slug"]
    sites = Sites.list_sites_for_user(conn.assigns.current_user.id)

    case Enum.find(sites, &(&1.slug == slug)) do
      nil ->
        conn
        |> fail(:not_found, "You have no site #{slug}: masthead sites list has yours.")
        |> halt()

      site ->
        assign(conn, :site, site)
    end
  end

  defp fail(conn, status, message), do: conn |> put_status(status) |> json(%{error: message})
end
