defmodule MastheadWeb.AdminLive.ThemePreview do
  @moduledoc """
  What a theme looks like, small: its author's first picture, or else a sketch of a site in
  the theme's own colors.
  """
  use Phoenix.Component

  alias Masthead.Themes

  # Which color token is what, by the names authors tend to use.
  @roles [
    {"--sketch-bg", ~w(background bg paper surface)},
    {"--sketch-ink", ~w(ink text fg foreground)},
    {"--sketch-accent", ~w(accent primary brand)}
  ]
  @role_keys Enum.flat_map(@roles, &elem(&1, 1))

  attr :theme, :map, required: true, doc: "with its images loaded"
  attr :tokens, :map, default: %{}, doc: "the values a site gave the theme's tokens"

  def theme_preview(assigns) do
    ~H"""
    <span class="theme-sketch" aria-hidden="true" style={sketch_style(@theme, @tokens)}>
      <img :if={image(@theme)} src={Themes.image_url(image(@theme))} alt="" loading="lazy" />
      <span :if={image(@theme) == nil} class="sketch-page">
        <span class="sketch-nav"><b></b><i></i><i></i><i></i></span>
        <span class="sketch-hero"><b></b><b></b><i></i><em></em></span>
        <span class="sketch-cards"><i></i><i></i><i></i></span>
      </span>
    </span>
    """
  end

  defp image(%{images: [image | _]}), do: image
  defp image(_theme), do: nil

  defp sketch_style(theme, tokens) do
    colors = colors(theme.manifest, tokens)
    roles = for {name, keys} <- @roles, color = find(colors, keys), do: "#{name}:#{color}"
    Enum.join(roles ++ cards(colors), ";")
  end

  # The theme's other colors, on the three blocks at the bottom.
  defp cards(colors) do
    colors
    |> Enum.reject(&role?/1)
    |> Enum.take(3)
    |> Enum.with_index(1)
    |> Enum.map(fn {{_key, color}, index} -> "--sketch-card-#{index}:#{color}" end)
  end

  defp role?({key, _color}), do: key in @role_keys

  defp find(colors, keys), do: Enum.find_value(keys, &color(colors, &1))

  defp color(colors, key) do
    case List.keyfind(colors, key, 0) do
      {_key, color} -> color
      nil -> nil
    end
  end

  defp colors(manifest, tokens) do
    for %{"type" => "color", "key" => key} = token <- manifest["tokens"] || [],
        color = Enum.find([tokens[key], token["default"]], &hex?/1),
        do: {key, color}
  end

  # They come from the theme's author and go in a `style`.
  defp hex?(color), do: is_binary(color) and color =~ ~r/\A#[0-9a-fA-F]{3,8}\z/
end
