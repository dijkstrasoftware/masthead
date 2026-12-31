defmodule MastheadWeb.AdminLive.ThemeOptions do
  @moduledoc """
  The fields a theme gives each form, product or service (such as `form_options`), as a
  section of the page where that is edited.

  `init/3` sets it up and takes care of the events of `SettingsFields`. The page puts
  `<.theme_options>` in its form, calls `merge/2` with what was typed, and stores
  `values/1`.
  """
  use Phoenix.Component

  import Phoenix.LiveView, only: [attach_hook: 4]

  alias Masthead.{Themes, Uploads}
  alias Masthead.Themes.Manifest
  alias MastheadWeb.AdminLive.SettingsFields

  @picker "theme-options-file-picker"

  @doc """
  `kind` is the theme's field list, and `stored` the values this record has. Can be done
  again on the same page, for another record.
  """
  def init(socket, kind, stored), do: socket |> attach() |> load(kind, stored)

  defp attach(%{assigns: %{theme_options: _options}} = socket), do: socket

  defp attach(socket) do
    socket
    |> attach_hook(:theme_options, :handle_event, &on_event/3)
    |> attach_hook(:theme_options_file, :handle_info, &on_info/2)
  end

  defp load(socket, kind, stored) do
    site = socket.assigns.site
    fields = site |> Themes.manifest_for_site() |> Manifest.option_fields(kind)
    fields = SettingsFields.fields_for(fields, site)

    assign(socket,
      theme_options: %{
        fields: fields,
        values: SettingsFields.hydrate(stored || %{}, fields),
        containers: SettingsFields.containers(),
        uploads: Uploads.list_uploads(site.id)
      }
    )
  end

  @doc "Folds submitted params into the values."
  def merge(socket, params) when is_map(params) do
    fields = socket.assigns.theme_options.fields
    put_values(socket, &SettingsFields.merge_params(&1, params, fields))
  end

  def merge(socket, _nothing_submitted), do: socket

  @doc "The values as they are stored."
  def values(%{assigns: %{theme_options: %{values: values, fields: fields}}}),
    do: SettingsFields.canonicalize(values, fields)

  defp put_values(socket, fun), do: change(socket, :values, fun)

  defp change(socket, key, fun),
    do: update(socket, :theme_options, &Map.update!(&1, key, fun))

  # ---- events ----

  defp on_event("toggle_container", %{"handle" => handle} = params, socket) do
    {:halt,
     change(socket, :containers, &SettingsFields.toggle_container(&1, handle, params["kind"]))}
  end

  defp on_event("add_list_item", %{"key" => key}, socket) do
    fields = socket.assigns.theme_options.fields
    socket = put_values(socket, &SettingsFields.add_item(&1, fields, key))
    values = socket.assigns.theme_options.values
    {:halt, change(socket, :containers, &SettingsFields.open_last_item(&1, values, key))}
  end

  defp on_event("remove_list_item", %{"key" => key, "id" => id}, socket),
    do: {:halt, put_values(socket, &SettingsFields.remove_item(&1, key, id))}

  defp on_event("reorder_list", %{"key" => key, "ids" => ids}, socket),
    do: {:halt, put_values(socket, &SettingsFields.reorder(&1, key, ids))}

  defp on_event("clear_meta", place, socket), do: {:halt, put_file(socket, place, "")}
  defp on_event(_event, _params, socket), do: {:cont, socket}

  defp on_info({:file_picked, upload, %{"meta" => _key} = place}, socket) do
    socket = change(socket, :uploads, fn _old -> Uploads.list_uploads(socket.assigns.site.id) end)
    {:halt, put_file(socket, place, if(upload, do: to_string(upload.id), else: ""))}
  end

  defp on_info(_message, socket), do: {:cont, socket}

  defp put_file(socket, %{"meta" => key, "sub" => sub, "item" => id}, value),
    do: put_values(socket, &SettingsFields.put_list_item_value(&1, key, id, sub, value))

  defp put_file(socket, %{"meta" => key, "sub" => sub}, value),
    do: put_values(socket, &SettingsFields.put_object_value(&1, key, sub, value))

  defp put_file(socket, %{"meta" => key}, value),
    do: put_values(socket, &SettingsFields.put_value(&1, key, value))

  # ---- the section ----

  attr :options, :map, required: true
  attr :prefix, :string, required: true, doc: "such as `product[product_options]`"

  def theme_options(assigns) do
    assigns = assign(assigns, picker: "#" <> @picker)

    ~H"""
    <section :if={SettingsFields.any_visible?(@options.fields)} class="settings-section">
      <header class="settings-section-head">
        <h2>Theme</h2>
        <p>Extras of the theme this site has.</p>
      </header>
      <SettingsFields.settings_fields
        fields={@options.fields}
        values={@options.values}
        prefix={@prefix}
        picker_target={@picker}
        site_uploads={@options.uploads}
        containers={@options.containers}
      />
    </section>
    """
  end

  attr :site, :map, required: true

  @doc "The file picker those fields use. Goes outside the form."
  def theme_options_picker(assigns) do
    assigns = assign(assigns, id: @picker)

    ~H"""
    <.live_component
      module={MastheadWeb.AdminLive.FilePicker}
      id={@id}
      site={@site}
      accept={~w(.png .jpg .jpeg .gif .webp .svg .ico .pdf)}
      clearable
    />
    """
  end
end
