defmodule Masthead.CLI.Tools do
  @moduledoc """
  What the Masthead CLI, and an AI agent using it, can do to a site: a fixed list
  of tools, each with a JSON Schema for its input (docs/cli.md).

  A tool goes through the same contexts as the admin screens, so the same rules
  hold and open screens follow along. What it says no with is written for an agent
  to act on: what was wrong, and what is allowed.

  Files don't fit in a tool's JSON input. Themes and uploads have endpoints of their
  own in `MastheadWeb.CliController`, which end up in `activate_theme/2` and
  `upload_view/1` here.

  Not here on purpose: deleting a site, its members and its license. Those stay with
  a person in the admin.
  """

  alias Masthead.{Content, CustomDomains, Growth, Licenses, Repo, Sites, Themes, Uploads}
  alias Masthead.CLI.ModuleTools
  alias Masthead.Themes.{Choices, Loader, Manifest, OptionValues, Support, Theme}

  @string %{type: "string"}
  @boolean %{type: "boolean"}
  @ref %{type: ["string", "integer"], description: "Its slug, or its id."}
  @theme_ref %{type: ["string", "integer"], description: "Its slug, name or id."}
  @names %{type: "array", items: %{type: "string"}}
  @values %{type: "object", description: "Values by field key; null resets one to its default."}

  @page %{
    title: @string,
    slug: Map.put(@string, :description, "The address, /<slug>. From the title when left out."),
    format: %{
      type: "string",
      enum: ["markdown", "html", "theme"],
      description: "markdown (default), html (a Liquid template), or theme (a theme page)."
    },
    body: Map.put(@string, :description, "The content; a theme page has none."),
    template: Map.put(@string, :description, "For format theme: the theme page, from get_theme."),
    published: Map.put(@boolean, :description, "Drafts (false, the default) aren't public."),
    show_in_nav: @boolean,
    page_options: @values,
    filter_tags: Map.put(@names, :description, "Only list posts with one of these tags."),
    homepage: Map.put(@boolean, :description, "true serves this page at /. It must be published.")
  }

  @post %{
    title: @string,
    slug:
      Map.put(@string, :description, "The address, /posts/<slug>. From the title by default."),
    format: %{type: "string", enum: ["markdown", "html"], description: "markdown by default."},
    body: @string,
    excerpt: Map.put(@string, :description, "A sentence or two for lists and search engines."),
    published: Map.put(@boolean, :description, "Drafts (false, the default) aren't public."),
    tags: Map.put(@names, :description, "All of its tags, by name; new ones are made."),
    post_options: @values
  }

  @listing %{
    search: @string,
    status: %{type: "string", enum: ["all", "published", "draft"]},
    limit: %{type: "integer", description: "At most this many; 100 by default, 500 at most."}
  }

  # {kind, name, description, properties, required}
  @tools [
    {:read, "get_site",
     "The site's settings, address, homepage and theme, and how much content it has.", %{}, []},
    {:write, "update_site",
     "Changes the site's settings. Only what is given changes. title and description are what visitors and search engines see.",
     %{
       name: @string,
       title: @string,
       description: @string,
       homepage: %{
         type: ["string", "integer", "null"],
         description: "The published page to serve at /; null for the theme's post list."
       },
       css_overrides: Map.put(@string, :description, "CSS put after the theme's own.")
     }, []},
    {:write, "change_address",
     "Moves the site to another subdomain. The old address stops working at once.",
     %{slug: @string}, ["slug"]},
    {:write, "set_online",
     "Takes the site offline for visitors, or brings it back. Only undoes an owner's own take-down.",
     %{online: @boolean}, ["online"]},
    {:read, "list_themes",
     "Themes by where they are: installed on the site (default), mine (uploaded by you), or the marketplace. Yours say in used_by which sites an update changes.",
     %{
       from: %{type: "string", enum: ["installed", "mine", "marketplace"]},
       search: @string,
       module: %{
         type: "string",
         enum: Support.keys(),
         description: "Only themes that support it."
       }
     }, []},
    {:read, "get_theme",
     "What a theme can be set up with: the modules it supports, its tokens, page, post, form, product and service options, and theme pages with theirs. Of the site's own theme, the token values too.",
     %{
       theme: %{
         type: ["string", "integer"],
         description: "Its slug, name or id; the site's own theme when left out."
       }
     }, []},
    {:write, "use_theme",
     "Puts the site on a theme, installing it first when needed. Token values the new theme also knows stay.",
     %{theme: @theme_ref}, ["theme"]},
    {:write, "set_theme_tokens",
     "Sets the site's theme tokens: colors, fonts, logo, menus, whatever the theme declares (get_theme). Tokens not given stay. An object or list is replaced whole.",
     %{tokens: @values}, ["tokens"]},
    {:read, "list_pages", "The site's pages, without their bodies.", @listing, []},
    {:read, "get_page", "One page, with its body.", %{page: @ref}, ["page"]},
    {:write, "create_page", "Makes a page. It is a draft unless published is true.", @page,
     ["title"]},
    {:write, "update_page",
     "Changes a page. Only what is given changes; page_options not given stay.",
     Map.put(@page, :page, @ref), ["page"]},
    {:write, "delete_page", "Deletes a page for good.", %{page: @ref}, ["page"]},
    {:read, "list_posts", "The site's posts, newest first, without their bodies.",
     Map.put(@listing, :tag, Map.put(@string, :description, "Only posts with this tag's slug.")),
     []},
    {:read, "get_post", "One post, with its body.", %{post: @ref}, ["post"]},
    {:write, "create_post", "Makes a post. It is a draft unless published is true.", @post,
     ["title"]},
    {:write, "update_post",
     "Changes a post. Only what is given changes; post_options not given stay.",
     Map.put(@post, :post, @ref), ["post"]},
    {:write, "delete_post", "Deletes a post for good.", %{post: @ref}, ["post"]},
    {:read, "list_tags", "The site's tags.", %{}, []},
    {:write, "create_tag", "Makes a tag. create_post and update_post make missing ones too.",
     %{name: @string}, ["name"]},
    {:write, "delete_tag", "Deletes a tag, and takes it off every post.", %{tag: @string},
     ["tag"]},
    {:read, "list_uploads",
     "The site's files: the id a file field takes, and the url to use in a body.",
     %{search: @string, limit: @listing.limit}, []},
    {:write, "delete_upload", "Deletes a file for good. What shows it loses it.",
     %{upload: %{type: "integer", description: "Its id."}}, ["upload"]},
    {:read, "get_domain", "The site's custom domain: its state, and the DNS records to make.",
     %{}, []},
    {:write, "set_domain",
     "Gives the site a domain of its own (needs a site license). Answers the DNS records to make.",
     %{domain: @string}, ["domain"]},
    {:write, "check_domain",
     "Checks the domain's DNS records and certificate, and moves it along. Call it again until it is active.",
     %{}, []},
    {:write, "remove_domain", "Takes the custom domain off the site.", %{}, []}
  ]

  # Those of modules come and go with the `modules` feature.
  defp tools, do: @tools ++ ModuleTools.tools()
  defp tool(name), do: Enum.find(tools(), &(elem(&1, 1) == name))

  @doc "Every tool with its input as JSON Schema."
  def definitions do
    for {kind, name, description, properties, required} <- tools() do
      %{
        name: name,
        kind: kind,
        description: description,
        input_schema: %{
          type: "object",
          properties: properties,
          required: required,
          additionalProperties: false
        }
      }
    end
  end

  @doc """
  Runs tool `name` on `site` as `user`. Returns `{:ok, answer}`, a map or list for
  JSON, or `{:error, why}`.
  """
  def call(site, user, name, input) when is_map(input) do
    with :ok <- check_input(name, input),
         {:ok, answer} <- run(name, site, user, input) do
      if elem(tool(name), 0) == :write, do: Growth.touch(user.id)
      {:ok, answer}
    else
      {:error, %Ecto.Changeset{} = changeset} -> {:error, changeset_error(changeset)}
      {:error, messages} when is_list(messages) -> {:error, Enum.join(messages, "\n")}
      {:error, why} when is_binary(why) -> {:error, why}
    end
  end

  # A misspelled key would otherwise be dropped without a word.
  defp check_input(name, input) do
    case tool(name) do
      {_kind, _name, _description, properties, required} ->
        known = Enum.map(Map.keys(properties), &to_string/1)
        missing = for key <- required, is_nil(input[key]), do: "#{key} is required"

        unknown =
          for key <- Map.keys(input) -- known,
              do: "#{key} isn't one of its inputs: #{Enum.join(known, ", ")}"

        if missing ++ unknown == [], do: :ok, else: {:error, missing ++ unknown}

      nil ->
        {:error, "There is no tool #{name}: masthead tools lists them."}
    end
  end

  # ---- the site ----

  defp run("get_site", site, _user, _input), do: {:ok, site_view(site)}

  defp run("update_site", site, _user, input) do
    attrs =
      input
      |> Map.take(~w(name title description))
      |> put_given(input, "css_overrides", "theme_css_overrides")

    with {:ok, attrs} <- put_homepage(attrs, site, input),
         {:ok, site} <- Sites.update_settings(site, attrs),
         do: {:ok, site_view(site)}
  end

  defp run("change_address", site, _user, %{"slug" => slug}) do
    with {:ok, site} <- Sites.update_slug(site, %{"slug" => slug}), do: {:ok, site_view(site)}
  end

  defp run("set_online", site, _user, %{"online" => false}) do
    if site.disabled_at do
      {:error, "The site is offline already."}
    else
      with {:ok, site} <- Sites.take_offline(site), do: {:ok, site_view(site)}
    end
  end

  defp run("set_online", site, _user, %{"online" => true}) do
    cond do
      is_nil(site.disabled_at) ->
        {:ok, site_view(site)}

      Sites.taken_offline?(site) ->
        with {:ok, site} <- Sites.enable_site(site), do: {:ok, site_view(site)}

      site.disabled_reason == "no_verified_member" ->
        {:error, "The site comes back once one of its members confirms their email address."}

      true ->
        {:error, "Masthead took this site offline; contact support."}
    end
  end

  defp run("set_online", _site, _user, _input), do: {:error, "online: must be true or false"}

  # ---- themes ----

  defp run("list_themes", site, user, input) do
    search = text(input["search"])

    modules = List.wrap(input["module"])
    supporting = fn themes -> Enum.filter(themes, &Support.supports?(&1, modules)) end

    case input["from"] || "installed" do
      "installed" ->
        themes = Enum.filter(Themes.list_themes_for_site(site), &matches?(&1, search))
        {:ok, themes |> supporting.() |> theme_list(site)}

      "mine" ->
        {:ok, user.id |> Themes.list_themes(search) |> supporting.() |> with_use(site, user)}

      "marketplace" ->
        themes = user.id |> Themes.list_marketplace(:all, search) |> supporting.()
        {:ok, themes |> Enum.take(50) |> theme_list(site)}

      _ ->
        {:error, "from: must be one of installed, mine, marketplace"}
    end
  end

  defp run("get_theme", site, user, input) do
    with {:ok, theme} <- find_theme(site, user, input["theme"] || site.theme_id) do
      view =
        site
        |> theme_view(theme)
        |> Map.merge(%{
          tokens: Enum.map(tokens(theme.manifest), &field_view/1),
          page_options: Enum.map(options(theme.manifest, :page_options), &field_view/1),
          post_options: Enum.map(options(theme.manifest, :post_options), &field_view/1),
          form_options: Enum.map(options(theme.manifest, :form_options), &field_view/1),
          product_options: Enum.map(options(theme.manifest, :product_options), &field_view/1),
          service_options: Enum.map(options(theme.manifest, :service_options), &field_view/1),
          theme_pages: Enum.map(theme_pages(theme.manifest), &theme_page_view(theme.manifest, &1))
        })

      if theme.id == site.theme_id,
        do: {:ok, Map.put(view, :token_values, site.theme_tokens || %{})},
        else: {:ok, view}
    end
  end

  defp run("use_theme", site, user, %{"theme" => id}) do
    with {:ok, theme} <- find_theme(site, user, id), do: activate_theme(site, theme)
  end

  defp run("set_theme_tokens", site, _user, %{"tokens" => tokens}) do
    fields = site |> Themes.manifest_for_site() |> tokens()

    with {:ok, values} <- merge_values("tokens", fields, site.theme_tokens, tokens, site),
         {:ok, site} <- Sites.update_settings(site, %{"theme_tokens" => values}),
         do: {:ok, %{token_values: site.theme_tokens, url: Sites.public_url(site)}}
  end

  # ---- pages ----

  defp run("list_pages", site, _user, input) do
    with {:ok, opts} <- listing(input) do
      pages = Content.list_pages(site.id, opts)

      {:ok,
       %{total: Content.count_pages(site.id, opts), pages: Enum.map(pages, &page_view(&1, site))}}
    end
  end

  defp run("get_page", site, _user, %{"page" => ref}) do
    with {:ok, page} <- find_page(site, ref),
         do: {:ok, page |> page_view(site) |> Map.put(:body, page.body)}
  end

  defp run("create_page", site, user, input) do
    save_page(site, user, input, %Content.Page{}, &Content.create_page(site.id, &1))
  end

  defp run("update_page", site, user, %{"page" => ref} = input) do
    with {:ok, page} <- find_page(site, ref),
         do: save_page(site, user, input, page, &Content.update_page(page, &1))
  end

  defp run("delete_page", site, _user, %{"page" => ref}) do
    with {:ok, page} <- find_page(site, ref),
         {:ok, page} <- Content.delete_page(page),
         do: {:ok, %{deleted: page.slug}}
  end

  # ---- posts ----

  defp run("list_posts", site, _user, input) do
    with {:ok, opts} <- listing(input) do
      # The status and the tag are one filter there: a tag wins.
      opts = if tag = text(input["tag"]), do: Keyword.put(opts, :filter, tag), else: opts
      posts = Content.list_posts(site.id, opts)

      {:ok,
       %{total: Content.count_posts(site.id, opts), posts: Enum.map(posts, &post_view(&1, site))}}
    end
  end

  defp run("get_post", site, _user, %{"post" => ref}) do
    with {:ok, post} <- find_post(site, ref),
         do: {:ok, post |> post_view(site) |> Map.put(:body, post.body)}
  end

  defp run("create_post", site, user, input),
    do: save_post(site, user, input, %Content.Post{}, &Content.create_post(site.id, &1, user.id))

  defp run("update_post", site, user, %{"post" => ref} = input) do
    with {:ok, post} <- find_post(site, ref),
         do: save_post(site, user, input, post, &Content.update_post(post, &1))
  end

  defp run("delete_post", site, _user, %{"post" => ref}) do
    with {:ok, post} <- find_post(site, ref),
         {:ok, post} <- Content.delete_post(post),
         do: {:ok, %{deleted: post.slug}}
  end

  # ---- tags ----

  defp run("list_tags", site, _user, _input),
    do: {:ok, Enum.map(Content.list_tags(site.id), &tag_view/1)}

  defp run("create_tag", site, _user, %{"name" => name}) do
    with {:ok, tag} <- Content.create_tag(site.id, %{"name" => name}), do: {:ok, tag_view(tag)}
  end

  defp run("delete_tag", site, _user, %{"tag" => name}) do
    with {:ok, [tag]} <- find_tags(site, [name], "tag"),
         {:ok, tag} <- Content.delete_tag(tag),
         do: {:ok, %{deleted: tag.slug}}
  end

  # ---- files ----

  defp run("list_uploads", site, _user, input) do
    with {:ok, limit} <- limit(input) do
      opts = [search: text(input["search"])]
      uploads = Uploads.list_uploads(site.id, [{:limit, limit} | opts])

      {:ok,
       %{total: Uploads.count_uploads(site.id, opts), uploads: Enum.map(uploads, &upload_view/1)}}
    end
  end

  defp run("delete_upload", site, _user, %{"upload" => id}) do
    with true <- is_integer(id),
         %Uploads.Upload{} = upload <- Enum.find(Uploads.list_uploads(site.id), &(&1.id == id)),
         {:ok, upload} <- Uploads.delete_upload(upload) do
      {:ok, %{deleted: upload.filename}}
    else
      _ -> {:error, "There is no upload #{inspect(id)}: list_uploads has them."}
    end
  end

  # ---- the domain ----

  defp run("get_domain", site, _user, _input), do: {:ok, domain_view(site)}

  defp run("set_domain", site, _user, %{"domain" => domain}) do
    case CustomDomains.set_domain(site, domain) do
      {:ok, site} ->
        {:ok, domain_view(site)}

      {:error, :requires_license} ->
        {:error,
         "A custom domain needs a site license. A person buys one at " <>
           "#{MastheadWeb.Endpoint.url()}/#{site.slug}/settings."}

      {:error, changeset} ->
        {:error, changeset}
    end
  end

  defp run("check_domain", %{custom_domain: nil}, _user, _input),
    do: {:error, "The site has no custom domain yet: set_domain gives it one."}

  defp run("check_domain", site, _user, _input) do
    check =
      if site.custom_domain_status in ~w(pending_dns failed),
        do: &CustomDomains.verify/1,
        else: &CustomDomains.refresh_status/1

    case check.(site) do
      {:ok, site} -> {:ok, domain_view(site)}
      {:error, why, _site} -> {:error, why}
    end
  end

  defp run("remove_domain", site, _user, _input) do
    with {:ok, site} <- CustomDomains.clear_domain(site), do: {:ok, domain_view(site)}
  end

  defp run(name, site, _user, input), do: ModuleTools.run(name, site, input)

  # ---- shared with the theme endpoint ----

  @doc """
  Puts `site` on `theme`, installing it when it isn't yet. Token values the new theme
  can't take are dropped, and theme pages it has no template for are named. Refused when the
  site uses a module that the theme doesn't support.
  """
  def activate_theme(site, %Theme{} = theme) do
    fields = tokens(theme.manifest)

    kept =
      for {key, value} <- site.theme_tokens || %{},
          {:ok, cast} <- [
            OptionValues.merge(fields, %{}, %{key => value}, &Choices.find(site, &1, &2))
          ],
          into: %{},
          do: {key, cast[key]}

    with :ok <- Support.check_theme(site, theme),
         :ok <- install(site, theme),
         {:ok, site} <-
           Sites.update_settings(site, %{"theme_id" => theme.id, "theme_tokens" => kept}) do
      Loader.invalidate(theme.id)

      {:ok,
       Map.merge(theme_view(site, theme), %{
         url: Sites.public_url(site),
         pages_without_template: pages_without_template(site, theme)
       })}
    end
  end

  defp install(_site, %Theme{source: "built_in"}), do: :ok

  defp install(site, theme) do
    if theme.id in Themes.installed_theme_ids(site.id) do
      :ok
    else
      case Themes.install_theme(site, theme) do
        {:ok, _install} -> :ok
        {:error, _reason} -> {:error, "Theme #{theme.id} can't be installed on this site."}
      end
    end
  end

  defp pages_without_template(site, theme) do
    names = theme_pages(theme.manifest)

    for page <- Content.list_pages(site.id),
        page.format == "theme",
        page.template not in names,
        do: page.slug
  end

  @doc "An upload as the tools show it."
  def upload_view(upload) do
    %{
      id: upload.id,
      filename: upload.filename,
      content_type: upload.content_type,
      bytes: upload.byte_size,
      url: Uploads.url(upload)
    }
  end

  @doc "A changeset's errors as lines of `field: message`."
  def changeset_error(%Ecto.Changeset{} = changeset) do
    changeset
    |> without_replaced()
    |> Ecto.Changeset.traverse_errors(fn {message, opts} ->
      Enum.reduce(opts, message, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", fn _ ->
          if is_list(value), do: "", else: to_string_safe(value)
        end)
      end)
    end)
    |> Enum.flat_map(&error_lines/1)
    |> Enum.join("\n")
  end

  # A list that is replaced has its old items in the changeset too, which would
  # throw off the numbers of the new ones.
  defp without_replaced(changeset),
    do: %{changeset | changes: Map.new(changeset.changes, &current_items/1)}

  defp current_items({key, [%Ecto.Changeset{} | _] = items}),
    do: {key, Enum.reject(items, &(&1.action in [:replace, :delete]))}

  defp current_items(change), do: change

  # What is wrong inside a list, such as a form's fields, comes as a map per item.
  defp error_lines({field, problems}) do
    problems
    |> List.wrap()
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {problem, number} -> error_line(field, number, problem) end)
  end

  defp error_line(field, number, %{} = problems),
    do: problems |> Enum.flat_map(&error_lines/1) |> Enum.map(&"#{field} #{number}: #{&1}")

  defp error_line(field, _number, message), do: ["#{field}: #{message}"]

  defp to_string_safe(value) when is_binary(value) or is_number(value) or is_atom(value),
    do: to_string(value)

  defp to_string_safe(value), do: inspect(value)

  # ---- saving content ----

  defp save_page(site, user, input, page, save) do
    # Naming a template is asking for a theme page.
    input = if input["template"], do: Map.put_new(input, "format", "theme"), else: input
    format = input["format"] || page.format
    template = input["template"] || page.template
    manifest = Themes.manifest_for_site(site)

    Repo.transact(fn ->
      with :ok <- check_template(format, template, manifest),
           fields = page_fields(manifest, format, template),
           {:ok, attrs} <- content_attrs(input, page, "page_options", fields, site),
           {:ok, attrs} <- put_filter_tags(attrs, site, input),
           {:ok, page} <- save.(attrs),
           {:ok, site} <- set_homepage(site, page, input["homepage"]) do
        activated(user, page)
        {:ok, page_view(page, site)}
      end
    end)
  end

  defp save_post(site, user, input, post, save) do
    fields = site |> Themes.manifest_for_site() |> options(:post_options)

    Repo.transact(fn ->
      with {:ok, attrs} <- content_attrs(input, post, "post_options", fields, site),
           {:ok, attrs} <- put_post_tags(attrs, site, input),
           {:ok, post} <- save.(attrs) do
        activated(user, post)
        {:ok, post_view(post, site)}
      end
    end)
  end

  defp activated(user, %{published: true}), do: Growth.mark_activated(user.id, "written")
  defp activated(_user, _draft), do: :ok

  defp content_attrs(input, record, options_key, fields, site) do
    attrs = Map.take(input, ~w(title slug format template body excerpt published show_in_nav))

    case input do
      %{^options_key => %{} = changes} ->
        stored = Map.get(record, String.to_existing_atom(options_key))

        with {:ok, values} <- merge_values(options_key, fields, stored, changes, site),
             do: {:ok, Map.put(attrs, options_key, values)}

      %{^options_key => _other} ->
        {:error, "#{options_key}: must be an object"}

      _ ->
        {:ok, attrs}
    end
  end

  defp merge_values(label, fields, stored, changes, site) do
    with {:error, messages} <-
           OptionValues.merge(fields, stored, changes, &Choices.find(site, &1, &2)),
         do: {:error, Enum.map(messages, &"#{label}: #{&1}")}
  end

  defp check_template("theme", template, manifest) do
    names = theme_pages(manifest)

    cond do
      template in names -> :ok
      names == [] -> {:error, "template: the site's theme has no theme pages"}
      true -> {:error, "template: must be one of #{Enum.join(names, ", ")}"}
    end
  end

  defp check_template(_format, _template, _manifest), do: :ok

  defp page_fields(manifest, "theme", template),
    do: options(manifest["page_configs"][template], :page_options)

  defp page_fields(manifest, _format, _template), do: options(manifest, :page_options)

  defp put_post_tags(attrs, _site, input) when not is_map_key(input, "tags"), do: {:ok, attrs}

  defp put_post_tags(attrs, site, %{"tags" => names}) do
    with :ok <- check_names(names, "tags"),
         {:ok, tags} <- find_or_create_tags(site, names),
         do: {:ok, Map.put(attrs, "tag_ids", Enum.map(tags, & &1.id))}
  end

  defp put_filter_tags(attrs, _site, input) when not is_map_key(input, "filter_tags"),
    do: {:ok, attrs}

  defp put_filter_tags(attrs, site, %{"filter_tags" => names}) do
    with :ok <- check_names(names, "filter_tags"),
         {:ok, tags} <- find_tags(site, names, "filter_tags"),
         do: {:ok, Map.put(attrs, "filter_tag_ids", Enum.map(tags, & &1.id))}
  end

  defp check_names(names, key) do
    if is_list(names) and Enum.all?(names, &is_binary/1),
      do: :ok,
      else: {:error, "#{key}: must be a list of names"}
  end

  defp find_or_create_tags(site, names) do
    names
    |> Enum.uniq_by(&(Slug.slugify(&1) || &1))
    |> Enum.reduce_while({:ok, []}, fn name, {:ok, tags} ->
      case find_tags(site, [name], "tags") do
        {:ok, [tag]} ->
          {:cont, {:ok, [tag | tags]}}

        {:error, _missing} ->
          case Content.create_tag(site.id, %{"name" => name}) do
            {:ok, tag} -> {:cont, {:ok, [tag | tags]}}
            {:error, changeset} -> {:halt, {:error, "tags: " <> changeset_error(changeset)}}
          end
      end
    end)
  end

  # By name or slug: "Case Studies" and "case-studies" are the same tag.
  defp find_tags(site, names, key) do
    tags = Content.list_tags(site.id)
    found = Enum.map(names, fn name -> {name, Enum.find(tags, &tag_named?(&1, name))} end)

    case for {name, nil} <- found, do: inspect(name) do
      [] -> {:ok, Enum.map(found, &elem(&1, 1))}
      missing -> {:error, "#{key}: no tag #{Enum.join(missing, ", ")}; list_tags has them"}
    end
  end

  defp tag_named?(tag, name) when is_binary(name),
    do: tag.name == name or tag.slug == name or tag.slug == Slug.slugify(name)

  defp tag_named?(_tag, _name), do: false

  # ---- the homepage ----

  defp put_homepage(attrs, _site, input) when not is_map_key(input, "homepage"), do: {:ok, attrs}

  defp put_homepage(attrs, _site, %{"homepage" => nil}),
    do: {:ok, Map.put(attrs, "homepage_page_id", nil)}

  defp put_homepage(attrs, site, %{"homepage" => ref}) do
    with {:ok, page} <- find_page(site, ref),
         :ok <- check_homepage(page),
         do: {:ok, Map.put(attrs, "homepage_page_id", page.id)}
  end

  defp set_homepage(site, page, true) do
    with :ok <- check_homepage(page),
         do: Sites.update_settings(site, %{"homepage_page_id" => page.id})
  end

  defp set_homepage(%{homepage_page_id: id} = site, %{id: id}, false),
    do: Sites.update_settings(site, %{"homepage_page_id" => nil})

  defp set_homepage(site, _page, value) when value in [nil, false], do: {:ok, site}
  defp set_homepage(_site, _page, _value), do: {:error, "homepage: must be true or false"}

  defp check_homepage(%{published: true}), do: :ok

  defp check_homepage(page),
    do: {:error, "homepage: #{page.slug} is a draft; publish it first (published: true)"}

  # ---- finding things ----

  defp find_page(site, ref) do
    case Content.fetch_page(site.id, ref) do
      nil -> {:error, "There is no page #{inspect(ref)}: list_pages has them."}
      page -> {:ok, page}
    end
  end

  defp find_post(site, ref) do
    case Content.fetch_post(site.id, ref) do
      nil -> {:error, "There is no post #{inspect(ref)}: list_posts has them."}
      post -> {:ok, post}
    end
  end

  # Only themes this person could see in the admin: someone's private theme reads
  # as missing.
  @doc """
  The theme `ref` means to `user` on `site`: an id, a slug or a name. Several people
  can have a theme of one name, so yours goes first, then the site's, then the
  marketplace's.
  """
  def find_theme(site, user, ref) do
    themes = themes_meant(ref)
    installed = Themes.installed_theme_ids(site.id)

    yours = Enum.filter(themes, &(&1.owner_id == user.id))
    on_site = Enum.filter(themes, &(&1.source == "built_in" or &1.id in installed))
    in_marketplace = Enum.filter(themes, & &1.public)

    first_found = Enum.find([yours, on_site, in_marketplace], [], &(&1 != []))
    the_only_theme(first_found, ref)
  end

  defp the_only_theme([theme], _ref), do: {:ok, theme}

  defp the_only_theme([], ref),
    do: {:error, "There is no theme #{inspect(ref)}: list_themes has them."}

  defp the_only_theme(several, ref) do
    ids = Enum.map_join(several, ", ", &"#{&1.id} (#{&1.name} #{&1.version})")
    {:error, "Several themes are called #{ref}; give the id of one: #{ids}."}
  end

  # Every theme `ref` could be, also ones the user may not see.
  defp themes_meant(id) when is_integer(id), do: themes_with_id(id)

  defp themes_meant(ref) when is_binary(ref) do
    case Themes.list_themes_called(ref) do
      [] -> themes_with_id(ref)
      themes -> themes
    end
  end

  defp themes_meant(_ref), do: []

  defp themes_with_id(id) when is_integer(id) and id in 1..9_223_372_036_854_775_807,
    do: List.wrap(Themes.get_theme(id))

  defp themes_with_id(text) when is_binary(text) do
    case Integer.parse(text) do
      {id, ""} -> themes_with_id(id)
      _ -> []
    end
  end

  defp themes_with_id(_out_of_range), do: []

  defp listing(input) do
    with {:ok, limit} <- limit(input) do
      case input["status"] || "all" do
        "all" -> {:ok, [filter: :all, search: text(input["search"]), limit: limit]}
        "published" -> {:ok, [filter: :published, search: text(input["search"]), limit: limit]}
        "draft" -> {:ok, [filter: :draft, search: text(input["search"]), limit: limit]}
        _ -> {:error, "status: must be one of all, published, draft"}
      end
    end
  end

  defp limit(%{"limit" => limit}) when is_integer(limit) and limit in 1..500, do: {:ok, limit}
  defp limit(%{"limit" => _limit}), do: {:error, "limit: must be 1 to 500"}
  defp limit(_input), do: {:ok, 100}

  defp text(value) when is_binary(value) and value != "", do: value
  defp text(_value), do: nil

  defp matches?(_theme, nil), do: true

  defp matches?(theme, search),
    do: String.contains?(String.downcase(theme.name), String.downcase(search))

  defp put_given(attrs, input, from, to) do
    case input do
      %{^from => value} -> Map.put(attrs, to, value)
      _ -> attrs
    end
  end

  # ---- a persisted manifest ----

  defp tokens(%{"tokens" => tokens}) when is_list(tokens), do: tokens
  defp tokens(_manifest), do: []

  defp options(manifest, kind), do: Manifest.option_fields(manifest, kind)
  defp theme_pages(manifest), do: Loader.manifest_page_template_names(manifest)

  # ---- views ----

  @doc "The site as the tools show it."
  def site_view(site) do
    homepage = site.homepage_page_id && Content.fetch_page(site.id, site.homepage_page_id)
    theme = Themes.get_theme(site.theme_id)

    %{
      slug: site.slug,
      url: Sites.public_url(site),
      name: site.name,
      title: site.title,
      description: site.description,
      online: is_nil(site.disabled_at),
      homepage: homepage && homepage.slug,
      css_overrides: site.theme_css_overrides,
      theme: theme && theme_view(site, theme),
      custom_domain: site.custom_domain,
      licensed: Licenses.paid?(site),
      pages: Content.count_pages(site.id),
      posts: Content.count_posts(site.id),
      uploads: Uploads.count_uploads(site.id)
    }
  end

  defp theme_list(themes, site), do: Enum.map(themes, &theme_view(site, &1))

  defp with_use(themes, site, user) do
    slugs_by_theme = Themes.sites_using(Enum.map(themes, & &1.id))
    your_slugs = Enum.map(Sites.list_sites_for_user(user.id), & &1.slug)

    for theme <- themes do
      used_by = used_by(slugs_by_theme[theme.id] || [], your_slugs)
      Map.merge(theme_view(site, theme), %{public: theme.public, used_by: used_by})
    end
  end

  # Other people's sites are a number: whose they are isn't the author's to know.
  defp used_by(slugs, your_slugs) do
    {yours, others} = Enum.split_with(slugs, &(&1 in your_slugs))
    %{sites: yours, others: length(others)}
  end

  defp theme_view(site, theme) do
    %{
      id: theme.id,
      slug: theme.slug,
      name: theme.name,
      version: theme.version,
      description: theme.description,
      modules: Support.supported(theme),
      in_use: theme.id == site.theme_id
    }
  end

  defp theme_page_view(manifest, name) do
    config = manifest["page_configs"][name] || %{}

    %{
      template: name,
      label: config["label"],
      description: config["description"],
      page_options: Enum.map(options(config, :page_options), &field_view/1)
    }
  end

  # Without the keys that are null for most types.
  defp field_view(field) do
    field
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.replace_lazy("fields", &Enum.map(&1, fn nested -> field_view(nested) end))
  end

  defp page_view(page, site) do
    %{
      id: page.id,
      title: page.title,
      slug: page.slug,
      url: Sites.public_url(site) <> "/" <> page.slug,
      format: page.format,
      template: page.template,
      published: page.published,
      show_in_nav: page.show_in_nav,
      homepage: page.id == site.homepage_page_id,
      page_options: page.page_options
    }
  end

  defp post_view(post, site) do
    %{
      id: post.id,
      title: post.title,
      slug: post.slug,
      url: Sites.public_url(site) <> "/posts/" <> post.slug,
      format: post.format,
      excerpt: post.excerpt,
      published: post.published,
      published_at: post.published_at,
      tags: if(Ecto.assoc_loaded?(post.tags), do: Enum.map(post.tags, & &1.name), else: []),
      post_options: post.post_options
    }
  end

  defp tag_view(tag), do: %{name: tag.name, slug: tag.slug}

  defp domain_view(site) do
    dns =
      if site.custom_domain && site.custom_domain_status != "active",
        do: CustomDomains.dns_instructions(site, CustomDomains.fly_ips())

    %{
      domain: site.custom_domain,
      status: site.custom_domain_status,
      last_error: site.custom_domain_last_error,
      dns_records: dns
    }
  end
end
