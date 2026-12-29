defmodule Masthead.Themes.AssetBaseTest do
  # Not async: the storage adapter is configured for the whole VM.
  use Masthead.DataCase

  alias Masthead.{Accounts, Sites, Themes}
  alias Masthead.Themes.{Loader, Package}

  defmodule OtherHost do
    @moduledoc "Files on disk, served from another host: as on S3, without one."
    defdelegate stream_into(dir, key, source), to: Masthead.Storage.Local
    defdelegate read(path), to: Masthead.Storage.Local
    def url(path), do: "https://cdn.example/" <> path
  end

  setup do
    Themes.Seed.run()
    config = Application.get_env(:masthead, Masthead.Storage)
    on_exit(fn -> Application.put_env(:masthead, Masthead.Storage, config || []) end)

    unique = System.unique_integer([:positive])

    {:ok, user} =
      Accounts.register_user(%{
        "email" => "assets-#{unique}@example.com",
        "password" => "password1234"
      })

    %{user: user, slug: "assets#{unique}"}
  end

  defp use_adapter(adapter) do
    config = Application.get_env(:masthead, Masthead.Storage) || []
    Application.put_env(:masthead, Masthead.Storage, Keyword.put(config, :adapter, adapter))
  end

  defp install(slug, user) do
    files = %{
      "manifest.json" => Jason.encode!(%{name: "A", slug: slug, version: "1.0.0", tokens: []}),
      "theme.css" => "",
      "templates/layout.liquid" => "{{ 'a.woff2' | asset_url: theme.asset_base }}",
      "templates/index.liquid" => "",
      "templates/post.liquid" => "",
      "templates/page.liquid" => "",
      "templates/not_found.liquid" => "",
      "assets/a.woff2" => "font"
    }

    entries = for {name, body} <- files, do: {String.to_charlist(name), body}
    path = Path.join(System.tmp_dir!(), slug <> ".zip")
    {:ok, _} = :zip.create(String.to_charlist(path), entries)
    on_exit(fn -> File.rm(path) end)

    {:ok, theme} = Package.install(path, user.id)
    theme
  end

  test "assets are linked where the storage serves them", %{user: user, slug: slug} do
    use_adapter(OtherHost)
    theme = install(slug, user)
    base = "https://cdn.example/#{theme.storage_path}/assets"

    # As cached by the install, and as read again after a restart.
    assert Loader.fetch!(theme).asset_base == base
    Loader.invalidate(theme.id)
    assert Loader.fetch!(theme).asset_base == base

    {:ok, site} = Sites.create_site(%{"slug" => slug, "name" => "A"}, user)
    {:ok, _} = Sites.update_settings(site, %{"theme_id" => theme.id})

    conn = %{Phoenix.ConnTest.build_conn() | host: slug <> ".lvh.me"}

    html =
      conn |> Phoenix.ConnTest.dispatch(MastheadWeb.Endpoint, :get, "/") |> Map.get(:resp_body)

    assert html =~ base <> "/a.woff2"
  end

  test "on local disk they stay on the site itself", %{user: user, slug: slug} do
    theme = install(slug, user)
    assert Loader.fetch!(theme).asset_base == "/uploads/#{theme.storage_path}/assets"
  end
end
