defmodule MastheadWeb.ThemePreviewTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest
  import MastheadWeb.AdminLive.ThemePreview

  alias Masthead.Themes.{Theme, ThemeImage}

  defp theme(tokens, images \\ []),
    do: %Theme{manifest: %{"tokens" => tokens}, images: images}

  defp color(key, default), do: %{"key" => key, "type" => "color", "default" => default}

  test "sketches a site in the theme's colors, and in those the site chose" do
    theme =
      theme([
        color("accent", "#112233"),
        color("background", "#fffaf3"),
        color("pink", "#ffd3df")
      ])

    html = render_component(&theme_preview/1, theme: theme)
    assert html =~ "--sketch-accent:#112233"
    assert html =~ "--sketch-bg:#fffaf3"
    assert html =~ "--sketch-card-1:#ffd3df"

    html = render_component(&theme_preview/1, theme: theme, tokens: %{"accent" => "#abcdef"})
    assert html =~ "--sketch-accent:#abcdef"
  end

  test "takes nothing but a color from a theme or a site" do
    theme = theme([color("accent", "red;background:url(//x.example)")])
    tokens = %{"accent" => "#fff;position:fixed"}

    html = render_component(&theme_preview/1, theme: theme, tokens: tokens)
    refute html =~ "x.example"
    refute html =~ "position"
  end

  test "shows the author's first picture when there is one" do
    image = %ThemeImage{storage_path: "themes/cover.png"}
    html = render_component(&theme_preview/1, theme: theme([], [image]))
    assert html =~ "cover.png"
    refute html =~ "sketch-page"
  end
end
