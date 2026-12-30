defmodule Masthead.CLI.Instructions do
  @moduledoc """
  What `masthead instructions` prints: how to build a site through the CLI, for an AI
  agent that has never seen Masthead, with the site as it is now.

  This is the contract between the platform and those agents. Whatever changes in the
  theme variables (`Masthead.Themes.Presenter`), the field types
  (`Masthead.Themes.Manifest`) or the tools has to change here too.
  """

  alias Masthead.CLI.Tools
  alias Masthead.Modules
  alias Masthead.Themes
  alias Masthead.Themes.Loader

  @guide """
  ## How to work

  - `masthead call <tool> '<json>'` reads or changes the site; `masthead tools` lists the
    tools and `masthead tools <name>` shows one's input. `-` instead of the JSON reads it
    from stdin, and `--body-file about.md` fills in `body` from a file, which saves
    quoting a page of Markdown into a shell.
  - A write is live at once: this is the real site. Make pages and posts as drafts
    (the default) while unsure, then publish them with `published: true`.
  - A refusal says what is wrong and what is allowed. Fix the input; don't retry it.
  - Check your work: fetch the page's public `url` and read the HTML. Drafts aren't
    served there.
  - Ask the person before deleting content you didn't make, changing the site's address,
    or taking it offline.

  ## Building a whole site

  1. Find out what the site is for: its name, audience, pages, tone and look. Ask the
     person what you can't know, such as prices, contact details and opening hours.
     Never invent facts about a real business.
  2. `update_site`: name, title and description.
  3. The look, one of:
     - The theme it has: `get_theme`, then `set_theme_tokens`.
     - One from the marketplace: `masthead theme list --marketplace`, then
       `masthead theme use <name>`.
     - One the person made before: `masthead theme pull <name>` gets its files, to change
       and push again.
     - One of your own, when the person wants a design made for them (see below).
  4. `masthead upload logo.png hero.jpg`: each answers an `id` (for `file` fields) and a
     `url` (for bodies).
  5. `create_page` for each page. A theme page (`format: "theme"`) takes its words from
     `page_options`; Markdown suits pages of plain text.
  6. The homepage: `homepage: true` on a published page. Without one, `/` is the theme's
     list of posts.
  7. `create_post` for articles and news, if the site has them.
  8. Fetch every page, and follow the menu's links.

  ## What a site is made of

  - **Pages** live at `/<slug>`, and published ones are in the menu unless `show_in_nav`
    is false. The homepage is never in the menu.
  - **Posts** live at `/posts/<slug>`, are listed newest first, and have tags and an
    excerpt.
  - **Formats.** `markdown`: HTML in it is shown as text, not rendered. `html`: a Liquid
    template with the same variables as the theme, not filtered, so `<style>`, `<script>`
    and `<iframe>` work; escape a literal `{{` with `{% raw %}`. `theme` (pages only): a
    template from the theme, filled in through `page_options`.
  - **Options.** `page_options` and `post_options` hold values for the fields the theme
    declares; `get_theme` lists them. `file` fields take an upload's id. An `object` or
    `list` field is replaced whole, so send all of it. `null` goes back to the default.
  - **Files.** png, jpg, gif, webp, svg, ico and pdf, up to 8 MB each. Shrink photos to
    about 2000 pixels wide first.

  ## Making a theme

      masthead new my-theme          # a complete starter theme, in ./my-theme
      cd my-theme
      masthead validate              # checks it
      masthead preview --no-editor   # renders it on http://localhost:4010 with sample content
      masthead theme push            # puts it on the site
      masthead theme push --bump     # every push after that: the version has to go up

  A theme belongs to the account that pushed it, and pushing a new version changes every
  site that uses it, at once. When there are others than this one, `theme push` stops and
  says which. Ask the person before you repeat it with `--yes`; to change only this site,
  give the theme another `slug` in its manifest and push that.

      manifest.json                  name, slug, version, and the fields people can set
      theme.css                      reaches the layout as {{ theme.css }}
      templates/layout.liquid        the whole document; {{ content }} is the page in it
      templates/index.liquid         the post list, at / without a homepage, and /search
      templates/post.liquid          one post
      templates/page.liquid          one markdown or html page
      templates/not_found.liquid     the 404
      templates/pages/<name>.liquid  a theme page (optional), such as home or contact
      templates/pages/<name>.json    its label, description and page_options
      assets/                        images, fonts, css and js

  `manifest.json`:

      {
        "name": "My Theme", "slug": "my-theme", "version": "1.0.0", "render_version": "v1",
        "tokens": [
          {"key": "accent", "label": "Accent", "type": "color", "default": "#2563eb", "category": "Look"},
          {"key": "logo", "label": "Logo", "type": "file", "default": ""},
          {"key": "footer_links", "label": "Footer links", "type": "list", "item_label": "Link", "fields": [
            {"key": "label", "label": "Label", "type": "string", "default": ""},
            {"key": "url", "label": "URL", "type": "url", "default": ""}
          ]}
        ],
        "page_options": [], "post_options": []
      }

  - Field types: `color`, `string`, `text`, `url`, `length`, `number`, `boolean`, `file`,
    `select` (with `options`), and `object` and `list`, which hold `fields` of the other
    types, one level deep. All but `object` and `list` need a `default`.
  - Always set `"render_version": "v1"`. Without it a theme gets an older contract that
    has no `post_options`.
  - Every token that isn't an `object` or `list` is also a CSS variable, its key with
    hyphens: `accent` is `var(--accent)`, `max_width` is `var(--max-width)`. A `file` token becomes `url(…)`, for backgrounds.
  - A page config (`templates/pages/home.json`) is
    `{"label": "Home", "description": "…", "page_options": [fields]}`.

  Templates are Liquid (`{% if %}`, `{% for %}`, `{% assign %}`), without `include` or
  `render`. Nothing is escaped for you: write `{{ post.title | escape }}`, and only
  `body_html`, `content` and the CSS raw.

  | Variable | What it holds |
  | --- | --- |
  | `site` | `name`, `title`, `description`, `slug`, `css_overrides`, `homepage_slug` |
  | `theme` | `css`, `tokens.<key>`, `asset_base`, `name`, `version` |
  | `pages` | the menu: `title`, `url`, `slug` of each |
  | `page` | `title`, `slug`, `url`, `format`, `template`, `page_options.<key>` |
  | `posts` | each `title`, `url`, `slug`, `excerpt`, `published_at`, `tags`, `post_options.<key>` |
  | `post` | the same, of the post shown |
  | `posts_by_tag["<slug>"]` | the posts with that tag |
  | `tags`, `current_tag` | for a `?tag=<slug>` filter: `name`, `slug`, `active` |
  | `search_query`, `search_count` | on `/search?q=` |
  | `body_html` | the rendered body of the page or post |

  Filters besides Liquid's own: `{{ "logo.svg" | asset_url: theme.asset_base }}`,
  `{{ post.published_at | strftime: "%B %-d, %Y" }}`, `iso8601`, and
  `{{ posts | where_tag: "news" }}`.

  The layout has to have `<meta name="viewport">`, a `<title>`,
  `<style>{{ theme.css }}{{ site.css_overrides }}</style>`, a menu over `pages`, and
  `{{ content }}`.

  Make it a site for this person, not a template: put their words and pictures in
  options and tokens rather than in the templates, so that they can change them in the
  admin later. It should work on a phone, and its text should have enough contrast to
  read.
  """

  @module_guide """
  ## Modules

  A site can have modules, each on or off: `list_modules` says which. Only a person can add
  or cancel one, in the admin under Modules; some cost money, so ask rather than assume.

  - **forms**: `create_form`, then put its embed, such as `[form:contact]`, in a page's or
    post's `body`. Each form also has a page of its own at `/forms/<slug>`, to link to from a
    theme page. What visitors send stays with the people of the site.
  - **products**: `create_product`, published to be seen. They are listed at `/products`,
    each has a page at `/products/<slug>`, and `[products]` or `[products:<category>]` shows
    them in a body. `update_catalogue` sets the title, currency and the form its Order button
    opens. Never make up prices.
  - **ecommerce**, where `list_modules` has it: products with a price can be put in a cart
    and paid online. It brings the module products along. `update_shop` sets delivery and the
    contact address, `get_shop` says what is missing before the shop opens. A person has to
    connect the Stripe account, and handles orders and refunds. Ask for what you don't know:
    shipping costs, countries, where to pick up. Without this module there is no online
    payment.
  - **bookings**, where `list_modules` has it: visitors book a time at `/book`, or where a
    body has `[booking]`. `create_service` makes what can be booked, `update_bookings` sets
    the hours, time zone and contact address, and `get_bookings` says what is missing. Ask
    for the services, how long they take and the hours. A person handles the appointments.

  Embeds work in Markdown and `html` bodies, not in `page_options`. A theme can restyle what
  they show through its classes, which start with `mh-`.
  """

  @doc "The instructions for `site`, as Markdown."
  def text(site, user) do
    """
    # Building #{site.name} with the Masthead CLI

    Masthead publishes websites: a site has a theme, pages, posts and files. You work on
    one of them through the `masthead` command, as #{user.email}.

    ## The site now

    ```json
    #{Jason.encode!(Tools.site_view(site), pretty: true)}
    ```

    #{theme_summary(site)}

    #{@guide}
    #{module_guide()}
    """
  end

  defp module_guide, do: if(Modules.enabled?(), do: @module_guide, else: "")

  defp theme_summary(site) do
    case Loader.manifest_page_template_names(Themes.manifest_for_site(site)) do
      [] -> "Its theme has no theme pages."
      names -> "Its theme's pages (`template`): #{Enum.join(names, ", ")}."
    end
  end
end
