defmodule MastheadWeb.AdminLive.ThemeShow do
  @moduledoc """
  A theme's detail page: its description and preview gallery, plus the
  install panel. Reached from any marketplace card. Public themes are
  visible to everyone; private ones only to their author (or a platform
  admin).

  Installing happens here instead of in a modal — the sidebar picks the
  target site with a filterable dropdown, preselected from the marketplace's
  `?for=<site-slug>` context when there is one.

  The author edits the listing in place on this same page: a pencil on the
  description and on its tag row (tags come from the admin-curated list),
  an "add" tile at the end of the preview strip, and drag to reorder.
  Related themes (sharing tags) sit below the listing. Every editing event
  re-checks ownership — the markup is hidden for everyone else, but hidden
  markup isn't a permission check.
  """
  use MastheadWeb, :live_view

  import MastheadWeb.AdminLive.Components
  alias Masthead.Sites
  alias Masthead.Themes
  alias Masthead.Themes.Loader
  alias Masthead.Themes.Manifest
  alias Masthead.Themes.Theme
  alias Masthead.Themes.ThemeLink
  alias MastheadWeb.AdminLive.SettingsFields

  @max_image_bytes 8 * 1024 * 1024

  @impl true
  def mount(%{"theme_id" => id}, _session, socket) do
    theme = Themes.get_theme!(id) |> Masthead.Repo.preload([:owner, :tags])
    user = socket.assigns.current_user

    if visible?(theme, user) do
      {:ok,
       socket
       |> assign(
         page_title: theme.name,
         theme: theme,
         images: Themes.list_theme_images(theme.id),
         links: Themes.list_theme_links(theme.id),
         link_form: to_form(Themes.change_theme_link()),
         adding_link?: false,
         author: author(theme),
         tab: :description,
         tokens: manifest_tokens(theme),
         pages: theme_pages(theme),
         index: 0,
         zoomed?: false,
         sites: sites_for(user),
         site: nil,
         installed?: false,
         query: "",
         open?: false,
         editable?: editable?(theme, user),
         editing?: false,
         managing?: false,
         description_form: to_form(Themes.change_details(theme)),
         tags_editing?: false,
         all_tags: [],
         picked: [],
         related: Themes.related_themes(theme),
         upload_error: nil
       )
       |> allow_upload(:preview,
         accept: ~w(.png .jpg .jpeg .gif .webp),
         max_entries: 8,
         max_file_size: @max_image_bytes,
         auto_upload: true,
         progress: &save_preview/3
       )}
    else
      {:ok, socket |> put_flash(:error, "Theme not found.") |> redirect(to: ~p"/marketplace")}
    end
  rescue
    Ecto.NoResultsError ->
      {:ok, socket |> put_flash(:error, "Theme not found.") |> redirect(to: ~p"/marketplace")}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, select_site(socket, params["for"])}
  end

  # ---- gallery ----

  @impl true
  def handle_event("show_image", %{"index" => index}, socket) do
    {:noreply, assign(socket, index: String.to_integer(index))}
  end

  def handle_event("gallery_key", %{"key" => "Escape"}, socket) do
    {:noreply, assign(socket, zoomed?: false)}
  end

  def handle_event("gallery_key", %{"key" => key}, socket) do
    {:noreply, assign(socket, index: step_index(socket.assigns, key))}
  end

  def handle_event("zoom_image", %{"zoom" => zoom}, socket) do
    {:noreply, assign(socket, zoomed?: zoom == "1" and socket.assigns.images != [])}
  end

  # ---- install ----

  def handle_event("filter_sites", %{"site" => query}, socket) do
    {:noreply, assign(socket, query: query, open?: true)}
  end

  def handle_event("open_sites", _params, socket) do
    {:noreply, assign(socket, query: "", open?: true)}
  end

  def handle_event("close_sites", _params, socket) do
    {:noreply, assign(socket, open?: false)}
  end

  def handle_event("pick_site", %{"site" => slug}, socket) do
    {:noreply, socket |> select_site(slug) |> assign(open?: false)}
  end

  def handle_event("install", _params, socket) do
    %{theme: theme, site: site} = socket.assigns

    case site && Themes.install_theme(site, theme) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(installed?: true)
         |> push_event("celebrate", %{from: ".install-card"})
         |> put_flash(:info, "\"#{theme.name}\" installed on #{site.name}.")}

      {:error, :not_installable} ->
        {:noreply, put_flash(socket, :error, "That theme can't be installed on that site.")}

      nil ->
        {:noreply, put_flash(socket, :error, "Pick a site to install onto first.")}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not install that theme.")}
    end
  end

  def handle_event("uninstall", _params, socket) do
    %{theme: theme, site: site} = socket.assigns

    case site && Themes.uninstall_theme(site, theme.id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(installed?: false)
         |> put_flash(:info, "\"#{theme.name}\" removed from #{site.name}.")}

      {:error, :in_use} ->
        {:noreply,
         put_flash(socket, :error, "That theme is active on the site — pick another first.")}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("switch_tab", %{"tab" => tab}, socket) when tab in ~w(description detail) do
    {:noreply, assign(socket, tab: String.to_existing_atom(tab))}
  end

  # ---- inline editing (author only) ----

  def handle_event("edit_description", _params, socket) do
    {:noreply, assign(socket, editing?: socket.assigns.editable?)}
  end

  def handle_event("cancel_description", _params, socket) do
    form = to_form(Themes.change_details(socket.assigns.theme))
    {:noreply, assign(socket, editing?: false, description_form: form)}
  end

  def handle_event("validate_description", %{"theme" => params}, socket) do
    form = to_form(Themes.change_details(socket.assigns.theme, params), action: :validate)
    {:noreply, assign(socket, description_form: form)}
  end

  def handle_event("save_description", %{"theme" => params}, socket) do
    case editable(socket) && Themes.update_details(socket.assigns.theme, params) do
      {:ok, theme} ->
        {:noreply,
         socket
         |> assign(
           theme: theme,
           editing?: false,
           description_form: to_form(Themes.change_details(theme))
         )}

      {:error, changeset} ->
        {:noreply, assign(socket, description_form: to_form(changeset, action: :validate))}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("edit_tags", _params, socket) do
    {:noreply,
     assign(socket,
       tags_editing?: socket.assigns.editable?,
       all_tags: Themes.list_theme_tags(),
       picked: Enum.map(socket.assigns.theme.tags, & &1.id)
     )}
  end

  def handle_event("cancel_tags", _params, socket) do
    {:noreply, assign(socket, tags_editing?: false)}
  end

  def handle_event("pick_tags", %{"tag_ids" => ids}, socket) do
    {:noreply, assign(socket, picked: tag_ids(ids))}
  end

  def handle_event("save_tags", _params, socket) do
    case editable(socket) && Themes.set_theme_tags(socket.assigns.theme, socket.assigns.picked) do
      {:ok, theme} ->
        {:noreply,
         assign(socket, theme: theme, tags_editing?: false, related: Themes.related_themes(theme))}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("validate_preview", _params, socket) do
    {:noreply, assign(socket, upload_error: nil)}
  end

  def handle_event("cancel_preview", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :preview, ref)}
  end

  def handle_event("remove_preview", %{"id" => id}, socket) do
    image = Enum.find(socket.assigns.images, &(to_string(&1.id) == id))

    if image && editable(socket) do
      {:ok, _} = Themes.delete_theme_image(image)

      {:noreply,
       socket
       |> assign(images: Themes.list_theme_images(socket.assigns.theme.id), index: 0)
       |> put_flash(:info, "Image removed.")}
    else
      {:noreply, socket}
    end
  end

  def handle_event("reorder_previews", %{"ids" => ids}, socket) do
    theme = socket.assigns.theme

    if editable(socket) do
      Themes.reorder_theme_images(theme.id, Enum.map(ids, &String.to_integer/1))

      {:noreply,
       socket
       |> assign(images: Themes.list_theme_images(theme.id), index: 0)
       |> put_flash(:info, "Image order saved.")}
    else
      {:noreply, socket}
    end
  end

  # ---- listing links (author only) ----

  def handle_event("add_link", _params, socket) do
    {:noreply, assign(socket, adding_link?: socket.assigns.editable?)}
  end

  def handle_event("cancel_link", _params, socket) do
    {:noreply,
     assign(socket, adding_link?: false, link_form: to_form(Themes.change_theme_link()))}
  end

  def handle_event("validate_link", %{"theme_link" => params}, socket) do
    form = to_form(Themes.change_theme_link(%ThemeLink{}, params), action: :validate)
    {:noreply, assign(socket, link_form: form)}
  end

  def handle_event("save_link", %{"theme_link" => params}, socket) do
    theme = socket.assigns.theme

    case editable(socket) && Themes.add_theme_link(theme, params) do
      {:ok, _link} ->
        {:noreply,
         socket
         |> assign(
           links: Themes.list_theme_links(theme.id),
           adding_link?: false,
           link_form: to_form(Themes.change_theme_link())
         )}

      {:error, changeset} ->
        {:noreply, assign(socket, link_form: to_form(changeset, action: :validate))}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("remove_link", %{"id" => id}, socket) do
    link = Enum.find(socket.assigns.links, &(to_string(&1.id) == id))

    if link && editable(socket) do
      {:ok, _} = Themes.delete_theme_link(link)
      {:noreply, assign(socket, links: Themes.list_theme_links(socket.assigns.theme.id))}
    else
      {:noreply, socket}
    end
  end

  def handle_event("reorder_links", %{"ids" => ids}, socket) do
    theme = socket.assigns.theme

    if editable(socket) do
      Themes.reorder_theme_links(theme.id, Enum.map(ids, &String.to_integer/1))

      {:noreply,
       socket
       |> assign(links: Themes.list_theme_links(theme.id))
       |> put_flash(:info, "Link order saved.")}
    else
      {:noreply, socket}
    end
  end

  # ---- listing visibility & deletion (author only) ----

  def handle_event("open_manage", _params, socket) do
    {:noreply, assign(socket, managing?: socket.assigns.editable?)}
  end

  def handle_event("close_manage", _params, socket) do
    {:noreply, assign(socket, managing?: false)}
  end

  def handle_event("publish", _params, socket) do
    case editable(socket) && Themes.publish_theme(socket.assigns.theme) do
      {:ok, theme} ->
        {:noreply,
         socket
         |> assign(theme: theme)
         |> put_flash(:info, "\"#{theme.name}\" is live on the marketplace.")}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("unpublish", _params, socket) do
    case editable(socket) && Themes.unpublish_theme(socket.assigns.theme) do
      {:ok, theme} ->
        {:noreply,
         socket
         |> assign(theme: theme)
         |> put_flash(:info, "\"#{theme.name}\" is private again.")}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("delete", _params, socket) do
    theme = socket.assigns.theme

    case editable(socket) && Themes.delete_theme(theme) do
      {:ok, _} ->
        Themes.Loader.invalidate(theme.id)

        {:noreply,
         socket
         |> put_flash(:info, "Theme deleted.")
         |> redirect(to: ~p"/marketplace/my-themes")}

      {:error, {:in_use, names}} ->
        {:noreply, put_flash(socket, :error, theme_in_use_message(names))}

      _ ->
        {:noreply, put_flash(socket, :error, "Could not delete theme.")}
    end
  end

  defp theme_in_use_message(names) do
    count = length(names)
    site_word = if count == 1, do: "site", else: "sites"

    "Can't delete this theme — it's still installed on #{count} #{site_word}: " <>
      "#{Enum.join(names, ", ")}. Remove it there first."
  end

  defp error_to_string(:too_large), do: "That image is larger than 8 MB."
  defp error_to_string(:not_accepted), do: "Only PNG, JPG, GIF or WebP images."
  defp error_to_string(:too_many_files), do: "Up to 8 images."
  defp error_to_string(err), do: inspect(err)

  # auto_upload consumes each file as it finishes, so the strip fills in as
  # the images land — no separate "add" submit.
  defp save_preview(:preview, entry, socket) do
    theme = socket.assigns.theme

    if entry.done? and editable(socket) do
      consume_uploaded_entry(socket, entry, &add_image(&1, theme, entry))
      {:noreply, assign(socket, images: Themes.list_theme_images(theme.id), upload_error: nil)}
    else
      {:noreply, socket}
    end
  end

  defp add_image(%{path: path}, theme, entry) do
    Themes.add_theme_image(theme, %{filename: entry.client_name, path: path})
    {:ok, :ok}
  end

  # Arrow keys walk the gallery from anywhere on the page, wrapping at both
  # ends — except while a text field is open, where the arrows belong to the
  # caret. Those are the only places on this page you can be typing.
  defp step_index(%{index: index} = assigns, key) do
    if typing?(assigns), do: index, else: stepped(assigns, key)
  end

  defp typing?(%{editing?: editing?, open?: open?, adding_link?: adding_link?}),
    do: editing? or open? or adding_link?

  defp stepped(%{images: images, index: index}, "ArrowRight") when images != [],
    do: rem(index + 1, length(images))

  defp stepped(%{images: images, index: index}, "ArrowLeft") when images != [],
    do: rem(index + length(images) - 1, length(images))

  defp stepped(%{index: index}, _key), do: index

  defp editable(%{assigns: %{editable?: editable?}}), do: editable?

  # The hidden "" input keeps `tag_ids` in the params when every box is off.
  defp tag_ids(ids), do: for(id <- ids, id != "", do: String.to_integer(id))

  defp tag_locked?(tag, picked),
    do: length(picked) >= Theme.max_tags() and tag.id not in picked

  # A published listing is public — that's the point of the marketplace. An
  # unpublished one is only its author's (or a platform admin's) to see.
  defp visible?(%{public: true}, _user), do: true
  defp visible?(_theme, nil), do: false
  defp visible?(theme, user), do: theme.owner_id == user.id or user.admin

  defp sites_for(nil), do: []
  defp sites_for(user), do: Sites.list_sites_for_user(user.id)

  # Built-ins are maintained by the platform, not editable from here.
  defp editable?(_theme, nil), do: false
  defp editable?(%{source: "uploaded"} = theme, user), do: theme.owner_id == user.id or user.admin
  defp editable?(_theme, _user), do: false

  # A slug that doesn't name one of the user's sites (an empty `?for=`, say)
  # leaves nothing selected.
  defp select_site(socket, slug) do
    site = Enum.find(socket.assigns.sites, &(&1.slug == slug))

    installed? =
      site && MapSet.member?(Themes.installed_theme_ids(site.id), socket.assigns.theme.id)

    assign(socket, site: site, installed?: !!installed?, query: "")
  end

  defp matching_sites(%{sites: sites, query: ""}), do: sites

  defp matching_sites(%{sites: sites, query: query}) do
    Enum.filter(
      sites,
      &String.contains?(String.downcase(&1.name <> &1.slug), String.downcase(query))
    )
  end

  defp active?(%{site: %{theme_id: id}, theme: %{id: id}}), do: true
  defp active?(_assigns), do: false

  # Built-ins have no owner — they're maintained by the platform.
  defp author(%{owner: %{} = owner}) do
    %{
      user: owner,
      handle: owner.display_name,
      joined: Calendar.strftime(owner.inserted_at, "%B %Y"),
      published: Themes.published_count(owner.id)
    }
  end

  defp author(_theme), do: nil

  # Blank-line-separated blocks become real paragraphs. Rendering the raw
  # string with `white-space: pre-wrap` would also preserve the template's
  # own indentation, which reads as a stray indent before the first word.
  defp paragraphs(nil), do: []

  defp paragraphs(text) do
    text |> String.trim() |> String.split(~r/\n\s*\n/, trim: true)
  end

  defp theme_count(1), do: "1 published theme"
  defp theme_count(count), do: "#{count} published themes"

  defp manifest_tokens(%{manifest: m}) do
    SettingsFields.normalize_fields(Map.get(m, "tokens", Map.get(m, :tokens)))
  end

  defp theme_pages(%{manifest: m} = theme) do
    configs = page_configs(m)
    theme |> manifest_page_names() |> Enum.map(&page_entry(&1, configs))
  end

  defp manifest_page_names(%{manifest: m}), do: Loader.manifest_page_template_names(m)

  defp page_configs(m) do
    case Map.get(m, "page_configs", Map.get(m, :page_configs, %{})) do
      %{} = configs -> configs
      _ -> %{}
    end
  end

  defp page_entry(name, configs) do
    config = Map.get(configs, name) || %{}

    %{
      label: config["label"] || config[:label] || page_label(name),
      description: config["description"] || config[:description],
      options: SettingsFields.normalize_fields(Manifest.option_fields(config, :page_options))
    }
  end

  defp page_label(name), do: name |> String.replace(["-", "_"], " ") |> String.capitalize()

  defp render_version(%{manifest: m}) do
    Map.get(m, "render_version", Map.get(m, :render_version)) || "beta"
  end

  attr :field, :map, required: true

  defp token_field(%{field: %{type: "object"}} = assigns), do: token_container(assigns)
  defp token_field(%{field: %{type: "list"}} = assigns), do: token_container(assigns)

  defp token_field(assigns) do
    ~H"""
    <div class="token-readonly">
      <span class="token-readonly-head">
        {@field.label || @field.key}
        <span class="chip chip-neutral">{@field.type}</span>
      </span>
      <small :if={@field.description}>{@field.description}</small>
    </div>
    """
  end

  defp token_container(assigns) do
    ~H"""
    <details class="settings-group-field" open>
      <summary class="settings-group-summary">
        {@field.label || @field.key}
        <span class="chip chip-neutral">{@field.type}</span>
      </summary>
      <small :if={@field.description} class="muted">{@field.description}</small>
      <div class="settings-fields">
        <.token_field :for={sub <- @field.fields} field={sub} />
      </div>
    </details>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.marketplace_shell
      title={@theme.name}
      parents={[{"Marketplace", ~p"/marketplace"}]}
      current_user={@current_user}
      flash={@flash}
    >
      <:title_meta>
        <span class="chip chip-accent theme-card-version">v{@theme.version}</span>
        <%!-- Public/private is the author's own bookkeeping — a visitor only
              ever reaches published listings, so the chip tells them nothing. --%>
        <.theme_status :if={@current_user} theme={@theme} />
        <.theme_badge theme={@theme} />
      </:title_meta>
      <:actions>
        <button :if={@editable?} type="button" phx-click="open_manage" class="btn btn-primary">
          Manage
        </button>
        <.link :if={is_nil(@current_user)} navigate={~p"/marketplace"} class="btn">
          ← Back to marketplace
        </.link>
      </:actions>

      <div class="theme-detail">
        <div class="theme-detail-main">
          <figure class="theme-preview" phx-window-keydown="gallery_key">
            <figcaption class="theme-preview-chrome">
              <span class="theme-preview-dots" aria-hidden="true"><i></i><i></i><i></i></span>
              <span :if={@images != []} class="theme-preview-count">
                {@index + 1} of {length(@images)}
              </span>
            </figcaption>
            <div class={["theme-preview-stage", @images == [] && "is-empty"]}>
              <button
                :if={@images != []}
                type="button"
                class="theme-preview-zoom"
                phx-click="zoom_image"
                phx-value-zoom="1"
                aria-label="Enlarge preview"
              >
                <img
                  src={Themes.image_url(Enum.at(@images, @index))}
                  alt={"#{@theme.name} preview #{@index + 1}"}
                />
              </button>
              <p :if={@images == []} class="theme-preview-empty">No preview images yet.</p>
            </div>
          </figure>

          <div
            :if={@zoomed?}
            class="theme-lightbox"
            role="dialog"
            aria-modal="true"
            aria-label={"#{@theme.name} previews"}
          >
            <button
              type="button"
              class="theme-lightbox-backdrop"
              phx-click="zoom_image"
              phx-value-zoom="0"
              aria-label="Close preview"
            >
            </button>
            <div class="theme-lightbox-frame">
              <img
                class="theme-lightbox-image"
                src={Themes.image_url(Enum.at(@images, @index))}
                alt={"#{@theme.name} preview #{@index + 1}"}
              />
              <button
                type="button"
                class="theme-lightbox-close"
                phx-click="zoom_image"
                phx-value-zoom="0"
                aria-label="Close preview"
              >
                &times;
              </button>
              <div :if={length(@images) > 1}>
                <button
                  type="button"
                  class="theme-lightbox-arrow is-prev"
                  phx-click="gallery_key"
                  phx-value-key="ArrowLeft"
                  aria-label="Previous preview"
                >
                  ‹
                </button>
                <button
                  type="button"
                  class="theme-lightbox-arrow is-next"
                  phx-click="gallery_key"
                  phx-value-key="ArrowRight"
                  aria-label="Next preview"
                >
                  ›
                </button>
                <div class="theme-lightbox-dots">
                  <button
                    :for={{_image, i} <- Enum.with_index(@images)}
                    type="button"
                    class={["theme-lightbox-dot", i == @index && "is-active"]}
                    phx-click="show_image"
                    phx-value-index={i}
                    aria-label={"Show preview #{i + 1}"}
                    aria-current={i == @index && "true"}
                  >
                  </button>
                </div>
              </div>
            </div>
          </div>

          <div :if={length(@images) > 1 or @editable?} class="theme-thumbs">
            <div
              :if={@images != []}
              id="theme-thumb-strip"
              class="theme-thumb-strip"
              phx-hook={@editable? && "SortableList"}
              data-sortable-event="reorder_previews"
              data-sortable-axis="x"
            >
              <div
                :for={{image, i} <- Enum.with_index(@images)}
                id={"thumb-#{image.id}"}
                class="theme-thumb-wrap"
                draggable={@editable? && "true"}
                data-sortable-id={image.id}
              >
                <button
                  type="button"
                  class={["theme-thumb", i == @index && "is-active"]}
                  phx-click="show_image"
                  phx-value-index={i}
                  aria-label={"Show preview #{i + 1}"}
                  aria-current={i == @index && "true"}
                >
                  <img src={Themes.image_url(image)} alt="" loading="lazy" />
                </button>
                <button
                  :if={@editable?}
                  type="button"
                  class="theme-thumb-remove"
                  phx-click="remove_preview"
                  phx-value-id={image.id}
                  data-confirm="Remove this image?"
                  aria-label={"Remove preview #{i + 1}"}
                >
                  &times;
                </button>
              </div>
            </div>

            <form :if={@editable?} id="preview-upload" phx-change="validate_preview">
              <label
                id="theme-thumb-add"
                class="theme-thumb-add"
                phx-hook="ImageCompress"
                phx-drop-target={@uploads.preview.ref}
              >
                <input type="file" multiple accept="image/*" class="js-image-picker" />
                <.live_file_input upload={@uploads.preview} />
                <span class="theme-thumb-add-icon" aria-hidden="true">+</span>
                <span class="theme-thumb-add-label">Add image</span>
              </label>
            </form>
          </div>

          <p :for={err <- upload_errors(@uploads.preview)} class="error">
            {error_to_string(err)}
          </p>
          <p :for={entry <- @uploads.preview.entries} class="muted theme-upload-progress">
            {entry.client_name} — {entry.progress}%
            <span :for={err <- upload_errors(@uploads.preview, entry)} class="error">
              {error_to_string(err)}
            </span>
          </p>

          <div class="admin-tabs">
            <button
              type="button"
              phx-click="switch_tab"
              phx-value-tab="description"
              class={["admin-tab", @tab == :description && "is-active"]}
            >
              Description
            </button>
            <button
              type="button"
              phx-click="switch_tab"
              phx-value-tab="detail"
              class={["admin-tab", @tab == :detail && "is-active"]}
            >
              Detail
            </button>
          </div>

          <section :if={@tab == :detail} class="theme-about">
            <section class="metrics">
              <div class="metric"><span class="num">{length(@tokens)}</span> tokens</div>
              <div class="metric"><span class="num">{length(@pages)}</span> pages</div>
              <div class="metric">
                <span class="chip chip-accent metric-chip">{render_version(@theme)}</span> renderer
              </div>
            </section>

            <h2>Tokens</h2>
            <p class="muted">Settings you can tweak on a site once this theme is installed.</p>

            <p :if={@tokens == []} class="muted">
              This theme doesn't expose any tokens — it renders the same on every site.
            </p>

            <div class="token-groups">
              <details
                :for={{category, tokens} <- SettingsFields.group_fields(@tokens)}
                class="token-group"
              >
                <summary class="token-group-summary">{category}</summary>
                <div class="settings-fields">
                  <.token_field :for={token <- tokens} field={token} />
                </div>
              </details>
            </div>

            <h2 class="theme-detail-heading">Pages</h2>
            <p class="muted">Page templates you can pick from when you create a page.</p>

            <p :if={@pages == []} class="muted">
              This theme ships no page templates — pages use its standard page layout.
            </p>

            <div class="token-groups">
              <details :for={page <- @pages} class="token-group">
                <summary class="token-group-summary">{page.label}</summary>
                <div class="settings-fields">
                  <small :if={page.description} class="muted">{page.description}</small>
                  <.token_field :for={field <- page.options} field={field} />
                </div>
              </details>
            </div>
          </section>

          <section :if={@tab == :description} class="theme-about">
            <p class="muted"><.theme_modules theme={@theme} /></p>
            <div class="theme-about-head">
              <h2>About this theme</h2>
              <button
                :if={@editable? and not @editing?}
                type="button"
                class="card-icon-btn"
                phx-click="edit_description"
                title="Edit description"
                aria-label="Edit description"
              >
                <.pencil_icon />
              </button>
            </div>

            <.form
              :if={@editing?}
              for={@description_form}
              phx-change="validate_description"
              phx-submit="save_description"
              class="theme-about-form"
            >
              <textarea
                id={@description_form[:description].id}
                name={@description_form[:description].name}
                rows="4"
                placeholder="Describe your theme — who it's for, what it looks like…"
              >{Phoenix.HTML.Form.normalize_value("textarea", @description_form[:description].value)}</textarea>
              <p :for={{msg, _} <- @description_form[:description].errors} class="error">{msg}</p>
              <div class="theme-about-actions">
                <button type="button" class="btn btn-sm" phx-click="cancel_description">
                  Cancel
                </button>
                <button type="submit" class="btn btn-sm btn-primary">Save description</button>
              </div>
            </.form>

            <p :for={para <- paragraphs(@theme.description)} :if={not @editing?}>{para}</p>
            <p :if={not @editing? and @theme.description in [nil, ""]} class="muted">
              {if @editable?,
                do: "No description yet — add one so people know what this theme is for.",
                else: "This theme doesn't have a description yet."}
            </p>

            <div
              :if={not @tags_editing? and (@theme.tags != [] or @editable?)}
              class="theme-tags"
            >
              <.link
                :for={tag <- @theme.tags}
                navigate={~p"/marketplace?#{[tag: tag.slug]}"}
                class="chip theme-tag"
              >
                {tag.name}
              </.link>
              <button
                :if={@editable? and @theme.tags == []}
                type="button"
                class="theme-tags-add"
                phx-click="edit_tags"
              >
                Add tags so people can find this theme.
              </button>
              <button
                :if={@editable? and @theme.tags != []}
                type="button"
                class="card-icon-btn"
                phx-click="edit_tags"
                title="Edit tags"
                aria-label="Edit tags"
              >
                <.pencil_icon />
              </button>
            </div>

            <form
              :if={@tags_editing?}
              id="theme-tags-form"
              phx-change="pick_tags"
              phx-submit="save_tags"
              class="theme-about-form theme-tags-form"
            >
              <input type="hidden" name="tag_ids[]" value="" />
              <p class="muted">Pick up to {Theme.max_tags()} — {length(@picked)} chosen.</p>
              <div class="theme-tag-options">
                <label
                  :for={tag <- @all_tags}
                  class={[
                    "theme-tag-option",
                    tag.id in @picked && "is-checked",
                    tag_locked?(tag, @picked) && "is-locked"
                  ]}
                >
                  <input
                    type="checkbox"
                    name="tag_ids[]"
                    value={tag.id}
                    checked={tag.id in @picked}
                    disabled={tag_locked?(tag, @picked)}
                  />
                  {tag.name}
                </label>
              </div>
              <div class="theme-about-actions">
                <button type="button" class="btn btn-sm" phx-click="cancel_tags">Cancel</button>
                <button type="submit" class="btn btn-sm btn-primary">Save tags</button>
              </div>
            </form>
          </section>

          <section :if={@related != []} class="related-themes">
            <h2>Similar themes</h2>
            <ul class="marketplace-grid">
              <li :for={t <- @related} id={"related-theme-#{t.id}"}>
                <article class="marketplace-card">
                  <div class="marketplace-thumb">
                    <.link
                      navigate={~p"/marketplace/themes/#{t.id}"}
                      class="marketplace-thumb-btn"
                      aria-label={"View #{t.name}"}
                    >
                      <img :if={first_image(t)} src={Themes.image_url(first_image(t))} alt="" />
                      <img
                        :if={is_nil(first_image(t))}
                        class="marketplace-thumb-placeholder"
                        src={placeholder_image(t)}
                        alt=""
                        loading="lazy"
                      />
                    </.link>
                  </div>
                  <div class="marketplace-card-meta">
                    <div class="marketplace-card-id">
                      <h3><.link navigate={~p"/marketplace/themes/#{t.id}"}>{t.name}</.link></h3>
                    </div>
                  </div>
                </article>
              </li>
            </ul>
          </section>
        </div>

        <aside class="theme-detail-aside">
          <section class="install-card">
            <h2>Install this theme</h2>
            <p :if={is_nil(@current_user)} class="muted">
              Themes install onto a Masthead site
            </p>
            <.link :if={is_nil(@current_user)} href={~p"/signup"} class="btn btn-primary btn-block">
              Create your site
            </.link>
            <p :if={is_nil(@current_user)} class="install-card-next">
              Already have one? <.link href={~p"/login"}>Log in</.link>
            </p>
            <p :if={@current_user && @sites == []} class="muted">
              You don't have any sites yet. <.link navigate={~p"/sites"}>Create one</.link> first.
            </p>

            <div :if={@sites != []} class="site-select" phx-click-away="close_sites">
              <form phx-change="filter_sites" autocomplete="off">
                <input
                  type="text"
                  id="install-site"
                  name="site"
                  class={["site-select-input", @open? && "is-open"]}
                  aria-label="Site to install this theme on"
                  value={if @open?, do: @query, else: @site && @site.name}
                  placeholder={if @site, do: @site.name, else: "Choose a site…"}
                  role="combobox"
                  aria-expanded={to_string(@open?)}
                  aria-controls="install-site-menu"
                  phx-focus="open_sites"
                  phx-debounce="150"
                  phx-window-keydown="close_sites"
                  phx-key="Escape"
                />
              </form>

              <ul :if={@open?} id="install-site-menu" class="site-select-menu" role="listbox">
                <li :for={site <- matching_sites(assigns)}>
                  <button
                    type="button"
                    class={["site-select-option", @site && @site.id == site.id && "is-selected"]}
                    role="option"
                    aria-selected={to_string(!!(@site && @site.id == site.id))}
                    phx-click="pick_site"
                    phx-value-site={site.slug}
                  >
                    <span class="site-select-name">{site.name}</span>
                    <span class="site-select-slug">{site.slug}</span>
                  </button>
                </li>
                <li :if={matching_sites(assigns) == []} class="site-select-empty">
                  No sites match "{@query}".
                </li>
              </ul>
            </div>

            <button
              :if={@sites != [] and not @installed?}
              type="button"
              phx-click="install"
              class="btn btn-primary btn-block"
              disabled={is_nil(@site)}
            >
              Install on this site
            </button>

            <button
              :if={@installed?}
              type="button"
              phx-click="uninstall"
              class="btn btn-block btn-installed"
              disabled={active?(assigns)}
            >
              {if active?(assigns), do: "Active theme", else: "Installed — remove"}
            </button>

            <p :if={@installed?} class="install-card-next">
              <.link navigate={~p"/#{@site.slug}/theme"}>
                Go to {@site.name}'s theme page →
              </.link>
            </p>
          </section>

          <section class="author-card">
            <div class="author-identity">
              <.user_avatar :if={@author} user={@author.user} class="author-avatar" />
              <span :if={is_nil(@author)} class="author-avatar" aria-hidden="true">M</span>
              <div class="author-lines">
                <.link
                  :if={@author}
                  navigate={~p"/marketplace?#{[author: @author.handle]}"}
                  class="author-name"
                >
                  {@author.handle}
                </.link>
                <span :if={is_nil(@author)} class="author-name">Masthead</span>
                <span :if={@author} class="author-meta">Member since {@author.joined}</span>
                <span :if={@author} class="author-meta">{theme_count(@author.published)}</span>
                <span :if={is_nil(@author)} class="author-meta">Built-in theme</span>
              </div>
            </div>

            <div :if={@links != [] or @editable?} class="author-links">
              <ul
                :if={@links != []}
                id="theme-links"
                class="theme-links"
                phx-hook={@editable? && "SortableList"}
                data-sortable-event="reorder_links"
              >
                <li
                  :for={link <- @links}
                  id={"theme-link-#{link.id}"}
                  class="theme-link"
                  draggable={@editable? && "true"}
                  data-sortable-id={link.id}
                >
                  <a href={link.url} target="_blank" rel="noopener noreferrer">{link.label}</a>
                  <button
                    :if={@editable?}
                    type="button"
                    class="theme-link-remove"
                    phx-click="remove_link"
                    phx-value-id={link.id}
                    data-confirm={"Remove the \"#{link.label}\" link?"}
                    aria-label={"Remove #{link.label}"}
                  >
                    &times;
                  </button>
                </li>
              </ul>

              <p :if={@links == [] and not @adding_link?} class="muted author-links-empty">
                Point people at your docs, source or support address.
              </p>

              <.form
                :if={@adding_link?}
                for={@link_form}
                phx-change="validate_link"
                phx-submit="save_link"
                class="link-form"
              >
                <input
                  type="text"
                  id={@link_form[:label].id}
                  name={@link_form[:label].name}
                  value={Phoenix.HTML.Form.normalize_value("text", @link_form[:label].value)}
                  placeholder="Label — Documentation, Support…"
                />
                <p
                  :for={{msg, _} <- @link_form[:label].errors}
                  :if={used_input?(@link_form[:label])}
                  class="error"
                >
                  {msg}
                </p>
                <input
                  type="text"
                  id={@link_form[:url].id}
                  name={@link_form[:url].name}
                  value={Phoenix.HTML.Form.normalize_value("text", @link_form[:url].value)}
                  placeholder="example.com/docs"
                />
                <p
                  :for={{msg, _} <- @link_form[:url].errors}
                  :if={used_input?(@link_form[:url])}
                  class="error"
                >
                  {msg}
                </p>
                <div class="link-form-actions">
                  <button type="button" class="btn btn-sm" phx-click="cancel_link">Cancel</button>
                  <button type="submit" class="btn btn-sm btn-primary">Add link</button>
                </div>
              </.form>

              <button
                :if={@editable? and not @adding_link?}
                type="button"
                class="author-add-link"
                phx-click="add_link"
              >
                + Add link
              </button>
            </div>
          </section>
        </aside>
      </div>

      <.manage_dialog :if={@managing?} theme={@theme} />
    </.marketplace_shell>
    """
  end

  # Visibility and deletion, out of the reading flow and behind one button —
  # they're the author's chrome, not part of the listing.
  attr :theme, :map, required: true

  defp manage_dialog(assigns) do
    ~H"""
    <div class="dialog-backdrop" phx-window-keydown="close_manage" phx-key="Escape">
      <button
        type="button"
        phx-click="close_manage"
        class="dialog-close-overlay"
        aria-label="Close"
        tabindex="-1"
      >
      </button>
      <div class="dialog">
        <header class="dialog-header">
          <h2>Manage theme</h2>
          <button type="button" phx-click="close_manage" class="dialog-close" aria-label="Close">
            &times;
          </button>
        </header>

        <div class="dialog-body">
          <section class="manage-row">
            <div>
              <h3>Visibility</h3>
              <p>
                {if @theme.public,
                  do: "Public — anyone can find and install this theme.",
                  else: "Private — only you can install it, on your own sites."}
              </p>
            </div>
            <button :if={not @theme.public} type="button" phx-click="publish" class="btn">
              Make public
            </button>
            <button :if={@theme.public} type="button" phx-click="unpublish" class="btn">
              Make private
            </button>
          </section>

          <section class="manage-row is-danger">
            <div>
              <h3>Delete theme</h3>
              <p>
                Removes the theme, its previews and its links for good. A theme installed
                on a site has to be removed there first.
              </p>
            </div>
            <button
              type="button"
              phx-click="delete"
              class="btn btn-danger"
              data-confirm={"Delete \"#{@theme.name}\"? This can't be undone."}
            >
              Delete
            </button>
          </section>
        </div>

        <footer class="dialog-footer">
          <button type="button" phx-click="close_manage" class="btn">Done</button>
        </footer>
      </div>
    </div>
    """
  end
end
