defmodule Masthead.Themes.Filters.V2 do
  @moduledoc """
  The filters of `Masthead.Themes.Filters`, for themes with `render_version` v2.

  What a visitor typed reaches those themes escaped already, so that a theme that forgets
  `| escape` can't be used against its visitors. `escape` therefore leaves alone what is
  escaped, and a theme can put it on everything.
  """
  alias Masthead.Themes.Filters

  defdelegate asset_url(filename, base), to: Filters
  defdelegate strftime(date, format), to: Filters
  defdelegate iso8601(date), to: Filters
  defdelegate where_tag(posts, slug), to: Filters
  defdelegate search(posts, query), to: Filters
  defdelegate escape(text), to: Solid.StandardFilter, as: :escape_once
end
