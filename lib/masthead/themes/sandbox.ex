defmodule Masthead.Themes.Sandbox do
  @moduledoc """
  Thin wrapper around `Solid` that pins parse/render to the configuration we
  consider safe for user-uploaded themes:

    * No file system — `{% include %}` and `{% render %}` (partials) are
      disabled in v1. If a template tries to use them, parsing fails with a
      clear error.
    * Custom filter allowlist via `Masthead.Themes.Filters`. Solid's
      standard filters (`escape`, `default`, `date`, ...) remain available.
    * Solid (and Liquid) **does not auto-escape**. Theme authors are
      expected to call `| escape` on user-supplied strings (`site.name`,
      `post.title`, ...). The renderer pre-sanitizes `body_html`, which is
      the one variable that intentionally emits raw HTML.
  """

  alias Masthead.Themes.{Filters, ModuleTag}
  alias Solid.Template

  @doc """
  Parse a template string. Returns `{:ok, %Solid.Template{}}` or
  `{:error, reason}`. A `render_version` of `"v2"` knows the tags of modules
  (`Masthead.Themes.ModuleTag`).
  """
  @spec parse(String.t(), String.t() | nil) :: {:ok, Template.t()} | {:error, term()}
  def parse(source, render_version \\ nil) when is_binary(source) do
    case Solid.parse(source, parse_options(render_version)) do
      {:ok, template} -> {:ok, template}
      {:error, %Solid.TemplateError{} = err} -> {:error, err}
      other -> {:error, other}
    end
  end

  defp parse_options("v2"), do: [tags: ModuleTag.tags()]
  defp parse_options(_render_version), do: []

  @doc """
  Render a previously-parsed template against the given context.

  Returns `{:ok, iodata, errors}` where `errors` is a (usually empty) list
  of per-tag rendering errors. Solid is strict-by-default — unknown
  variables render as empty strings rather than raising.
  """
  @spec render(Template.t(), map(), module()) :: {:ok, iodata(), list()} | {:error, term()}
  def render(%Template{} = template, context, filters \\ Filters) when is_map(context) do
    Solid.render(template, context, custom_filters: filters)
  end

  @doc """
  Best-effort reversal of the HTML entity-escaping that a browser form can
  apply to a body as it round-trips through an HTML `<textarea>`. Covers the
  entities `Phoenix.HTML.html_escape/1` emits (`&amp; &lt; &gt; &quot; &#39;`).

  Used as a *fallback*: a Liquid body that already parses is never unescaped,
  so legitimate entities in HTML text are preserved — this only rescues a body
  whose Liquid delimiters were escaped in transit (e.g. `&quot;` for `"`),
  which would otherwise fail to parse. `&amp;` is replaced last so an escaped
  entity like `&amp;lt;` resolves to `&lt;`, not `<`.
  """
  @spec html_unescape(String.t()) :: String.t()
  def html_unescape(s) when is_binary(s) do
    s
    |> String.replace("&lt;", "<")
    |> String.replace("&gt;", ">")
    |> String.replace("&quot;", "\"")
    |> String.replace("&#39;", "'")
    |> String.replace("&#x27;", "'")
    |> String.replace("&amp;", "&")
  end

  @doc """
  Convenience: parse + render in one shot. Useful for tiny strings (e.g.
  inlining a token-substituted CSS snippet); production rendering should
  cache the parsed template.
  """
  @spec render_string(String.t(), map(), module()) :: {:ok, iodata()} | {:error, term()}
  def render_string(source, context, filters \\ Filters) do
    with {:ok, template} <- parse(source),
         {:ok, out, _errs} <- render(template, context, filters) do
      {:ok, out}
    end
  end
end
