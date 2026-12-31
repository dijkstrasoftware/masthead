defmodule Masthead.Themes.Renderer.V2 do
  @moduledoc """
  Render contract v2, for themes whose manifest declares
  `"render_version": "v2"`: that of `Masthead.Themes.Renderer.V1`, and modules
  (`Masthead.Modules`) shown by the theme itself.

    * fields of the types `form`, `product` and `products` reach templates as the thing the
      owner picked (`Masthead.Themes.FieldResolver`)
    * modules have pages of their own, each with a template (`render_module/2`)
    * `modules` and `cart` are there on every page
    * what a visitor sends goes through tags such as `{% form %}`
      (`Masthead.Themes.ModuleTag`)
    * `escape` doesn't escape twice (`Masthead.Themes.Filters.V2`)

  Do not edit this module to change how themes render — copy it to a new
  version instead (see `Masthead.Themes.Renderer`). Fixing a crash or a
  security hole is fair game; changing output is not.
  """

  require Logger

  alias Masthead.Content
  alias Masthead.Themes.{CssSanitizer, FieldResolver, Filters, Manifest, ModulePresenter}
  alias Masthead.Themes.{Presenter, RenderCache, Sandbox, TagPosts}

  @doc """
  Render the site homepage (post list).

  Like `render_theme_page/1`, `tags`/`current_tag` are exposed (optional) so a
  theme can render a tag-filter bar on the index. A theme gates the bar on its
  own `show_tags` token; the data is always supplied.
  """
  def render_index(%{posts: posts, pages: pages} = assigns, entry) do
    current_tag = Map.get(assigns, :current_tag)

    render(assigns, entry, :index, %{
      "posts" => Presenter.posts(posts),
      "pages" => Presenter.pages(pages),
      "tags" => Presenter.tags(Map.get(assigns, :tags, []), current_tag && current_tag.slug),
      "current_tag" => Presenter.tag(current_tag),
      "post" => nil,
      "page" => nil,
      "body_html" => ""
    })
  end

  @doc """
  Render a single blog post. The full published-posts list is exposed as
  `posts` too, so a post template can pull related/tagged posts.
  """
  def render_post(%{post: post, pages: pages} = assigns, entry) do
    render(
      assigns,
      entry,
      :post,
      %{
        "post" => Presenter.post(post),
        "pages" => Presenter.pages(pages),
        "posts" => Presenter.posts(Map.get(assigns, :posts, [])),
        "page" => nil,
        "body_html" => Map.get(assigns, :body_html, "")
      },
      liquid_body: Map.get(assigns, :liquid_body)
    )
  end

  @doc """
  Render a standalone page (markdown or html). The full published-posts list
  is exposed as `posts` so any page can query posts by tag and render them as
  generic content blocks.
  """
  def render_page(%{page: page, pages: pages} = assigns, entry) do
    render(
      assigns,
      entry,
      :page,
      %{
        "page" => Presenter.page(page),
        "pages" => Presenter.pages(pages),
        "posts" => Presenter.posts(Map.get(assigns, :posts, [])),
        "post" => nil,
        "body_html" => Map.get(assigns, :body_html, "")
      },
      liquid_body: Map.get(assigns, :liquid_body)
    )
  end

  @doc """
  Render a theme page: a page whose layout is a Liquid template from the
  theme's `templates/pages/` folder (chosen via `page.template`). Theme pages
  have no editable body; they always receive the full (tag-filtered) post list,
  plus `tags`/`current_tag` so a template can render its own filter UI — which
  is how the former built-in "blog" format is now expressed as a theme page.
  """
  def render_theme_page(%{page: page, posts: posts, pages: pages} = assigns, entry) do
    current_tag = Map.get(assigns, :current_tag)

    render(assigns, entry, {:page_template, page.template}, %{
      "page" => Presenter.page(page),
      "posts" => Presenter.posts(posts),
      "pages" => Presenter.pages(pages),
      "tags" => Presenter.tags(Map.get(assigns, :tags, []), current_tag && current_tag.slug),
      "current_tag" => Presenter.tag(current_tag),
      "post" => nil,
      "body_html" => ""
    })
  end

  @doc "Render the site-scoped 404."
  def render_not_found(%{pages: pages} = assigns, entry) do
    render(assigns, entry, :not_found, %{
      "pages" => Presenter.pages(pages),
      "posts" => Presenter.posts(Map.get(assigns, :posts, [])),
      "post" => nil,
      "page" => nil,
      "body_html" => ""
    })
  end

  @doc """
  Render public search results. Reuses the theme's `index` template (so no
  new required template is introduced) and exposes `search_query` and
  `search_count` so a theme can branch on `{% if search_query %}` to show a
  results heading. `posts` is the already-filtered result set.
  """
  def render_search(%{posts: posts, query: query, pages: pages} = assigns, entry) do
    # Normalise a blank query to nil: an empty string is truthy in Liquid, so
    # leaving it as "" would render a "results for ''" heading on the
    # browse-everything view.
    search_query = if is_binary(query) and String.trim(query) != "", do: query, else: nil

    render(assigns, entry, :index, %{
      "posts" => Presenter.posts(posts),
      "pages" => Presenter.pages(pages),
      "tags" => [],
      "current_tag" => nil,
      "post" => nil,
      "page" => nil,
      "body_html" => "",
      "search_query" => search_query,
      "search_count" => length(posts)
    })
  end

  @doc """
  Render the page of a module (`Masthead.Themes.ModulePresenter.page/2`) in the template
  that belongs to it. `page` says what it is called, as for the owner's own pages.
  """
  def render_module(%{module: module, pages: pages} = assigns, entry) do
    render(assigns, entry, {:module, module}, %{
      "pages" => Presenter.pages(pages),
      "posts" => Presenter.posts(Map.get(assigns, :posts, [])),
      "post" => nil,
      "body_html" => ""
    })
  end

  # ---- core ----

  defp render(%{site: site} = assigns, entry, target, target_assigns, opts \\ []) do
    RenderCache.reset()
    texts = Manifest.effective_tokens(entry.manifest, site.theme_tokens || %{})
    context = ModulePresenter.context(site, entry.manifest, texts, assigns[:cart])
    tokens = FieldResolver.resolve(texts, entry.manifest.tokens, context)

    base_context = %{
      "site" => Presenter.site(site),
      "posts_by_tag" => %TagPosts{resolver: tag_posts_resolver(entry, context)},
      "modules" => ModulePresenter.modules(context),
      "cart" => ModulePresenter.cart_summary(context),
      "theme" => %{
        "name" => entry.theme.name,
        "slug" => entry.theme.slug,
        "version" => entry.theme.version,
        "asset_base" => entry.asset_base,
        "tokens" => tokens,
        "css" => composed_css(entry.css, tokens, entry.manifest)
      }
    }

    {template, module_assigns} = template(entry, target, context)

    inner_context =
      base_context
      |> Map.merge(target_assigns)
      |> Map.merge(module_assigns)
      |> compose_post_options(entry, context)
      |> compose_page_options(entry, context)
      |> render_liquid_body(Keyword.get(opts, :liquid_body))

    {:ok, inner_iodata, _errs} = Sandbox.render(template, inner_context, Filters.V2)
    inner_html = IO.iodata_to_binary(inner_iodata)

    layout_context = Map.put(inner_context, "content", inner_html)
    layout_template = Map.fetch!(entry.templates, :layout)
    {:ok, layout_iodata, _errs} = Sandbox.render(layout_template, layout_context, Filters.V2)

    IO.iodata_to_binary(layout_iodata)
  end

  # A module's page isn't in the database, so what templates know about it is made here.
  defp template(entry, {:module, module}, context) do
    {name, title, url, variables} = ModulePresenter.page(module, context)

    page = %{
      "title" => title,
      "slug" => String.trim_leading(url, "/"),
      "url" => url,
      "format" => "module",
      "template" => nil,
      "module_template" => name,
      "page_options" => %{}
    }

    {Map.fetch!(entry.templates, String.to_existing_atom(name)), Map.put(variables, "page", page)}
  end

  defp template(entry, target, _context), do: {fetch_template!(entry, target), %{}}

  # Pick the inner template for a render target. A plain atom is one of the
  # fixed templates; `{:page_template, name}` is a theme page from the
  # `templates/pages/` folder. A theme page whose template is missing in the
  # current theme (theme switch, or the template was removed on a theme
  # update) falls back to the legacy `:blog` template if it's named "blog",
  # otherwise to the generic `:page` template — so the page still renders
  # rather than 500-ing.
  defp fetch_template!(entry, target) when is_atom(target) do
    Map.fetch!(entry.templates, target)
  end

  defp fetch_template!(entry, {:page_template, name}) do
    cond do
      is_binary(name) and Map.has_key?(entry.page_templates, name) ->
        entry.page_templates[name]

      name == "blog" and Map.has_key?(entry.templates, :blog) ->
        entry.templates[:blog]

      true ->
        Logger.warning(
          "theme page template #{inspect(name)} not found in theme #{entry.theme.slug}; " <>
            "falling back to :page"
        )

        Map.fetch!(entry.templates, :page)
    end
  end

  # Build the `slug -> [post_map]` resolver behind `posts_by_tag`. Each lookup
  # is a real, site-scoped DB query, done once per page.
  defp tag_posts_resolver(entry, %{site: site} = context) do
    fn slug ->
      RenderCache.fetch({:tag_posts, slug}, fn ->
        site.id
        |> Content.list_published_posts_by_tag(slug)
        |> Presenter.posts()
        |> Enum.map(&effective_post(&1, entry.manifest.post_options, context))
      end)
    end
  end

  # An "html" post/page body is itself Liquid: render it against the same
  # context the template gets (site, theme.tokens, posts, page.page_options, ...)
  # and expose the result as `body_html`. The body is author-trusted, so it's
  # NOT sanitized — raw HTML and <script> pass through, the same as a theme
  # template. A broken template is caught at save time (changeset validation),
  # but stay defensive at render: on any error fall back to the raw body
  # rather than 500-ing the public page.
  defp render_liquid_body(context, nil), do: context

  defp render_liquid_body(context, raw_body) when is_binary(raw_body) do
    body_html =
      case Sandbox.render_string(raw_body, context, Filters.V2) do
        {:ok, iodata} ->
          IO.iodata_to_binary(iodata)

        {:error, _err} ->
          # The body may have been entity-escaped in transit (a browser form
          # round-trip). Retry the unescaped form; only if that also fails do
          # we emit the raw body rather than 500 the page.
          case Sandbox.render_string(Sandbox.html_unescape(raw_body), context, Filters.V2) do
            {:ok, iodata} -> IO.iodata_to_binary(iodata)
            {:error, _err} -> raw_body
          end
      end

    Map.put(context, "body_html", body_html)
  end

  defp compose_post_options(assigns, entry, context) do
    fields = entry.manifest.post_options

    assigns
    |> Map.replace_lazy("post", &effective_post(&1, fields, context))
    |> Map.replace_lazy("posts", &effective_posts(&1, fields, context))
  end

  defp effective_posts(posts, fields, context) when is_list(posts),
    do: Enum.map(posts, &effective_post(&1, fields, context))

  defp effective_posts(posts, _fields, _context), do: posts

  defp effective_post(post, fields, context) when is_map(post),
    do: put_options(post, "post_options", fields, context)

  defp effective_post(post, _fields, _context), do: post

  defp compose_page_options(%{"page" => %{} = page} = assigns, entry, context) do
    fields = page_fields(entry, page["template"])
    Map.put(assigns, "page", put_options(page, "page_options", fields, context))
  end

  defp compose_page_options(assigns, _entry, _context), do: assigns

  # The settings of a theme page come from its sidecar config
  # (`templates/pages/<name>.json`), or [] when the page has no config.
  defp page_fields(entry, template) when template in [nil, ""], do: entry.manifest.page_options

  defp page_fields(entry, template) do
    case Map.get(entry.page_configs, template) do
      %{page_options: fields} when is_list(fields) -> fields
      _ -> []
    end
  end

  defp put_options(content, name, fields, context) do
    effective =
      fields
      |> Manifest.merge_fields(Map.get(content, name, %{}))
      |> FieldResolver.resolve(fields, context)

    Map.put(content, name, effective)
  end

  # Token overrides go AFTER the theme's CSS so they win in the cascade. Only
  # scalars have a CSS form: groups, lists and things of modules are for templates.
  defp composed_css(theme_css, tokens, manifest) do
    declarations =
      manifest.tokens
      |> Enum.reject(&(&1.type in ~w(object list) or &1.module != nil))
      |> Enum.sort_by(& &1.key)
      |> Enum.map_join(" ", &declaration(&1, tokens[&1.key]))
      |> String.trim()

    if declarations == "",
      do: theme_css,
      else: theme_css <> "\n:root { " <> declarations <> " }\n"
  end

  # File tokens carry a resolved URL — wrap it as `url(...)` so themes can
  # write `background: var(--header-image)`. Skip empty file tokens entirely
  # so we never emit a useless `--key: url();`. The URL is sanitized first;
  # we leave it unquoted because the sanitizer strips quotes, and storage
  # keys/slugs never contain spaces or parens.
  defp declaration(%{type: "file", key: key}, value) do
    case CssSanitizer.sanitize_token_value(value) do
      "" -> ""
      url -> "--#{kebab(key)}: url(#{url});"
    end
  end

  defp declaration(%{key: key}, value),
    do: "--#{kebab(key)}: #{CssSanitizer.sanitize_token_value(value)};"

  defp kebab(key), do: String.replace(key, "_", "-")
end
