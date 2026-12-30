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
  alias Masthead.Themes.Messages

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
  - Always set `"render_version": "v1"`, or `"v2"` for a theme that shows modules. Without
    it a theme gets an older contract that has no `post_options`.
  - Every token that isn't an `object` or `list` is also a CSS variable, its key with
    hyphens: `accent` is `var(--accent)`, `max_width` is `var(--max-width)`. A `file` token becomes `url(…)`, for backgrounds.
  - A page config (`templates/pages/home.json`) is
    `{"label": "Home", "description": "…", "page_options": [fields]}`.

  Templates are Liquid (`{% if %}`, `{% for %}`, `{% case %}`, `{% assign %}`), without
  `include` or `render`. To see whether a list has anything in it, write
  `{% if list.size > 0 %}`: `!= empty` is always true. Nothing is escaped for you: write `{{ post.title | escape }}`, and only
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

  - **forms**: `create_form`. Each form has a page at `/forms/<slug>`; to show one on another
    page, pick it in a field of the type `form` (see below). What visitors send stays with
    the people of the site.
  - **products**: `create_product`, published to be seen. They are listed at `/products`, by
    category at `/products?category=<name>`, and each has a page at `/products/<slug>`.
    `update_catalogue` sets the currency. Never make up prices.
  - **ecommerce**, where `list_modules` has it: products with a price can be put in a cart
    and paid online. It brings the module products along. `update_shop` sets delivery and the
    contact address, `get_shop` says what is missing before the shop opens. A person has to
    connect the Stripe account, and handles orders and refunds. Ask for what you don't know:
    shipping costs, countries, where to pick up. Without this module there is no online
    payment.
  - **bookings**, where `list_modules` has it: visitors book a time at `/book`.
    `create_service` makes what can be booked, `update_bookings` sets the hours, time zone
    and contact address, and `get_bookings` says what is missing. Ask for the services, how
    long they take and the hours. A person handles the appointments.

  **The theme shows them.** A module can only be on when the site's theme supports it, and a
  site can't change to a theme that lacks one it uses: `list_themes` with `module` finds
  those that do, and Default supports all. Where a form or products appear is a field of the
  theme: `get_theme` lists fields of the types `form`, `product`, `products` and `service` among the
  tokens, page options and post options. Set them like any other, with a form's or
  product's slug or id, or a service's name or id; `products` takes `all` or `category:<name>`. The theme's texts, such
  as the name of a button, are tokens too.

  ### Modules in a theme of your own

  `"modules": ["forms", "products", "ecommerce", "bookings"]` in `manifest.json`, with
  `"render_version": "v2"`, says what the theme supports; `ecommerce` needs `products`. For
  each there have to be templates, next to the others:

  | Module | Template | Address | Variables |
  | --- | --- | --- | --- |
  | forms | `form` | `/forms/<slug>` | `form` |
  | products | `products` | `/products` | `products`, `categories` (`name`, `url`, `active`), `current_category` |
  | products | `product` | `/products/<slug>` | `product` |
  | ecommerce | `cart` | `/cart` | `cart` |
  | ecommerce | `order` | `/orders/<token>` | `order` |
  | bookings | `services` | `/book` | `services` |
  | bookings | `times` | `/book/<service>` | `service`, `days`, `earlier` and `later` (addresses, or nil), `timezone`, `error` |
  | bookings | `booking_form` | `/book/<service>?at=…` | `booking`: `service`, `at`, `change_url`, `fields`, `error` |
  | bookings | `booking` | `/bookings/<token>` | `booking`: `service_name`, `at`, `minutes`, `status` (`booked`, `over`, `canceled`), `calendar_url`, `email` |

  `page.title` is a suitable heading on all of them. A page of the owner's with the same
  address goes first.

  Fields to pick something with: `{"key": "contact", "label": "Contact form", "type": "form"}`,
  and the types `product`, `products` and `service`; they have no `default`, and are nil while nothing
  is chosen. `form_options`, `product_options` and `service_options` are lists of fields
  that every form, product or service of the site gets, read as `form.options.<key>` and so on. A field
  with `"module": "products"` is only shown to an owner whose site has that module.

  What a visitor sends goes in a tag. It writes the `<form>` with its address and hidden
  inputs; all inside is yours. It takes a `class` and an `id`, and `form` an `about`:

      {% form page.page_options.contact, class: "contact" %}
        {% if form.error %}<p role="alert">{{ form.error | escape }}</p>{% endif %}
        {% for field in form.fields %}
          <label for="{{ field.id }}">{{ field.label | escape }}</label>
          <input id="{{ field.id }}" name="{{ field.name }}" type="{{ field.type }}" value="{{ field.value | escape }}">
          {% if field.error %}<p>{{ field.error | escape }}</p>{% endif %}
        {% endfor %}
        <button>{{ form.button_label | escape }}</button>
      {% endform %}

  | Tag | Inside it | What to put in it |
  | --- | --- | --- |
  | `{% form f %}` | `form` | an input per field, by its `type`: `text`, `email`, `tel`, `date`, `number`, `textarea`, `select` (`field.choices`: `value`, `selected`) and `checkbox` (`field.value`, `field.checked`) |
  | `{% add_to_cart p %}` | `product` | an input `quantity` and a button. Nothing is shown unless `product.buyable` |
  | `{% update_cart cart %}` | `cart` | per line an input named `line.quantity_name`, and a button; a button named `remove` with `line.id` as its value takes the line out |
  | `{% checkout cart %}` | `cart` | radio inputs named `delivery`, one per `cart.deliveries`, and a button that says that ordering means paying. Nothing is shown unless `cart.open` |
  | `{% book booking %}` | `booking` | in the template `booking_form`: an input per field, as in a form, and a button |
  | `{% cancel_booking booking %}` | `booking` | a button. Nothing is shown unless the appointment is still to come |

  | Variable | What it holds |
  | --- | --- |
  | `form` | `name`, `url`, `intro`, `button_label`, `fields`, `error`, `about`, `sent` with `success_message`, `options` |
  | `field` | `id`, `name`, `label`, `type`, `required`, `value`, `checked`, `choices`, `error` |
  | `product` | `name`, `url`, `summary`, `description` (HTML), `price`, `image`, `images`, `category`, `category_url`, `sold_out`, `stock`, `buyable`, `max_quantity`, `options` |
  | `cart` | on every page `count` and `url`; in the template `cart` also `lines`, `total`, `error`, `open`, `deliveries`, `terms` (`title`, `url`) |
  | `line` | `id`, `product`, `quantity`, `quantity_name`, `max_quantity`, `price`, `error` |
  | `delivery` | `value` (`pickup` or `shipping`), `price` (nil when free), `info`, `countries`, `selected` |
  | `order` | `number`, `url`, `status` (`pending`, `processing`, `paid`, `fulfilled`, `refunded`, `canceled`), `delivery`, `lines` (`name`, `quantity`, `price`), `shipping`, `total`, `pickup_info`, `email` |
  | `modules` | on every page, nil for one that is off: `modules.forms`, `modules.products` (`url`, `any`, `own_page`), `modules.ecommerce` (`open`), `modules.bookings` (`url`, `open`, `own_page`, `services`) |
  | `service` | `name`, `url`, `description`, `minutes`, `options` |
  | `day` | of `days`: `date` (2027-12-31), `weekday`, `day`, `month`, `year` and `times` (`time`, `url`) |
  | `at` | the same without `times`, and with `time` (09:30) |

  What Masthead says itself, such as "Please fill this in.", is English unless the theme has
  an `object` token named `form_texts`, `product_texts`, `shop_texts` or `booking_texts` with a field for it:

  #{Enum.map_join(Messages.groups(), "\n  ", fn {group, texts} -> "- `#{group}`: " <> Enum.map_join(texts, ", ", &"`#{elem(&1, 0)}`") end)}

  `weekdays` and `months` are the names in order, with commas between them.
  `{count}`, `{name}` and `{problem}` in a text are filled in. Give the texts of your own
  templates the same way, so that the owner can change them.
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
