defmodule MastheadWeb.AdminLive.FormEdit do
  @moduledoc "Making and changing a form and its fields."
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}
  on_mount {MastheadWeb.AdminLive.Hooks, {:module_on, "forms"}}

  import MastheadWeb.AdminLive.Components
  import MastheadWeb.AdminLive.ThemeOptions, only: [theme_options: 1, theme_options_picker: 1]
  alias Masthead.Forms
  alias Masthead.Forms.Form
  alias MastheadWeb.AdminLive.ThemeOptions

  @types [
    {"Short text", "text"},
    {"Long text", "textarea"},
    {"Email", "email"},
    {"Phone", "tel"},
    {"Choice", "select"},
    {"Date", "date"},
    {"Number", "number"},
    {"Checkbox", "checkbox"}
  ]

  @impl true
  def mount(params, _session, socket) do
    record = load(socket.assigns.site, params)
    title = if record.id, do: "Edit form", else: "New form"

    {:ok,
     socket
     |> assign(page_title: title, title: title, record: record, types: @types)
     |> ThemeOptions.init(:form_options, record.form_options)
     |> assign_params(to_params(record))}
  end

  defp load(site, %{"id" => id}), do: Forms.get_form!(site.id, id)
  defp load(_site, _params), do: Forms.starter()

  # The form as the browser would send it. Every change starts from this, also
  # the ones that aren't typed: adding, moving and removing a field.
  defp to_params(record) do
    fields = for field <- record.fields, do: Map.take(field, [:label, :type, :required, :options])
    keys = [:name, :slug, :intro, :button_label, :success_message, :notify]

    record
    |> Map.take(keys)
    |> Map.new(fn {key, value} -> {to_string(key), value} end)
    |> Map.merge(indexed(Enum.map(fields, &stringify/1)))
  end

  defp stringify(field), do: Map.new(field, fn {key, value} -> {to_string(key), value} end)

  defp indexed(fields) do
    by_index = fields |> Enum.with_index() |> Map.new(fn {field, i} -> {"#{i}", field} end)
    %{"fields" => by_index, "fields_sort" => Enum.map(0..(length(fields) - 1)//1, &"#{&1}")}
  end

  defp assign_params(socket, params, action \\ nil) do
    changeset = socket.assigns.record |> blank() |> Forms.change_form(params)
    form = to_form(%{changeset | action: action}, as: :form)
    assign(socket, params: params, form: form, fields: field_list(params))
  end

  # The starter's fields are in the params already.
  defp blank(%Form{id: nil}), do: %Form{fields: []}
  defp blank(record), do: record

  defp field_list(params),
    do: for(index <- params["fields_sort"] || [], do: params["fields"][index] || %{})

  @impl true
  def handle_event("validate", %{"form" => params}, socket) do
    socket = ThemeOptions.merge(socket, params["form_options"])
    {:noreply, assign_params(socket, params, :validate)}
  end

  def handle_event("add_field", _params, socket) do
    fields = socket.assigns.fields ++ [%{"type" => "text", "label" => ""}]
    {:noreply, put_fields(socket, fields)}
  end

  def handle_event("remove_field", %{"index" => index}, socket),
    do: {:noreply, put_fields(socket, List.delete_at(socket.assigns.fields, to_index(index)))}

  def handle_event("move_field", %{"index" => index, "by" => by}, socket) do
    from = to_index(index)
    to = max(from + String.to_integer(by), 0)
    {:noreply, put_fields(socket, Enum.slide(socket.assigns.fields, from, to))}
  end

  def handle_event("save", %{"form" => params}, socket) do
    socket = ThemeOptions.merge(socket, params["form_options"])
    params = Map.put(params, "form_options", ThemeOptions.values(socket))

    case save(socket.assigns.site, socket.assigns.record, params) do
      {:ok, form} ->
        {:noreply,
         socket
         |> put_flash(:info, "#{form.name} is saved.")
         |> push_navigate(to: ~p"/#{socket.assigns.site.slug}/forms")}

      # Kept as it is: only saving finds out that an address is taken.
      {:error, changeset} ->
        form = to_form(changeset, as: :form)
        {:noreply, socket |> assign_params(params) |> assign(form: form)}
    end
  end

  defp save(site, %Form{id: nil}, params), do: Forms.create_form(site, params)
  defp save(_site, form, params), do: Forms.update_form(form, params)

  defp put_fields(socket, fields),
    do: assign_params(socket, Map.merge(socket.assigns.params, indexed(fields)))

  defp to_index(text), do: String.to_integer(text)

  defp errors(field), do: Enum.map(field.errors, &elem(&1, 0))

  attr :field, :map, required: true

  defp error(assigns) do
    ~H"""
    <span :for={message <- errors(@field)} class="error">{message}</span>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title={@title}
      width={:narrow}
      parents={[{"Forms", ~p"/#{@site.slug}/forms"}]}
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:forms}
    >
      <.form
        for={@form}
        id="form-editor"
        phx-change="validate"
        phx-submit="save"
        class="form settings-form"
      >
        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Form</h2>
            <p>The name is the heading on the form's own page.</p>
          </header>
          <div class="settings-fields">
            <label>
              Name
              <input
                type="text"
                name={@form[:name].name}
                value={@form[:name].value}
                maxlength="100"
                phx-debounce="300"
              />
              <.error field={@form[:name]} />
            </label>
            <label>
              Address
              <input
                type="text"
                name={@form[:slug].name}
                value={@params["slug"]}
                placeholder="from the name"
                phx-debounce="blur"
              />
              <small>The form's own page is at /forms/ followed by this.</small>
              <.error field={@form[:slug]} />
            </label>
            <label>
              Introduction <textarea
                name={@form[:intro].name}
                rows="2"
                phx-debounce="300"
                phx-no-format
              >{"\n" <> to_string(@form[:intro].value)}</textarea>
              <.error field={@form[:intro]} />
            </label>
          </div>
        </section>

        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Fields</h2>
            <p>What you ask visitors, from top to bottom.</p>
          </header>
          <div class="settings-fields">
            <.inputs_for :let={field} field={@form[:fields]} skip_hidden>
              <div class="form-field-row" id={"field-row-#{field.index}"}>
                <input type="hidden" name="form[fields_sort][]" value={field.index} />
                <div class="form-field-main">
                  <label>
                    Question
                    <input
                      type="text"
                      name={field[:label].name}
                      value={field[:label].value}
                      maxlength="200"
                      phx-debounce="300"
                    />
                    <.error field={field[:label]} />
                  </label>
                  <label>
                    Type
                    <select name={field[:type].name}>
                      {Phoenix.HTML.Form.options_for_select(@types, field[:type].value)}
                    </select>
                  </label>
                </div>
                <label :if={field[:type].value == "select"}>
                  Choices, one per line <textarea
                    name={field[:options].name}
                    rows="3"
                    phx-debounce="300"
                    phx-no-format
                  >{"\n" <> to_string(field[:options].value)}</textarea>
                  <.error field={field[:options]} />
                </label>
                <div class="form-field-actions">
                  <label class="check-line">
                    <input type="hidden" name={field[:required].name} value="false" />
                    <input
                      type="checkbox"
                      name={field[:required].name}
                      value="true"
                      checked={field[:required].value in [true, "true"]}
                    /> Required
                  </label>
                  <button
                    type="button"
                    class="btn btn-sm"
                    phx-click="move_field"
                    phx-value-index={field.index}
                    phx-value-by="-1"
                    disabled={field.index == 0}
                    aria-label="Move up"
                  >
                    ↑
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm"
                    phx-click="move_field"
                    phx-value-index={field.index}
                    phx-value-by="1"
                    disabled={field.index == length(@fields) - 1}
                    aria-label="Move down"
                  >
                    ↓
                  </button>
                  <button
                    type="button"
                    class="btn btn-danger btn-sm"
                    phx-click="remove_field"
                    phx-value-index={field.index}
                  >
                    Remove
                  </button>
                </div>
              </div>
            </.inputs_for>
            <.error field={@form[:fields]} />
            <div>
              <button type="button" class="btn" phx-click="add_field">+ Add a field</button>
            </div>
          </div>
        </section>

        <section class="settings-section">
          <header class="settings-section-head">
            <h2>Sending</h2>
            <p>What happens when a visitor sends the form.</p>
          </header>
          <div class="settings-fields">
            <label>
              Button
              <input
                type="text"
                name={@form[:button_label].name}
                value={@form[:button_label].value}
                maxlength="60"
                phx-debounce="300"
              />
              <.error field={@form[:button_label]} />
            </label>
            <label>
              Thank-you message <textarea
                name={@form[:success_message].name}
                rows="2"
                phx-debounce="300"
                phx-no-format
              >{"\n" <> to_string(@form[:success_message].value)}</textarea>
              <.error field={@form[:success_message]} />
            </label>
            <label class="check-line">
              <input type="hidden" name={@form[:notify].name} value="false" />
              <input
                type="checkbox"
                name={@form[:notify].name}
                value="true"
                checked={@form[:notify].value in [true, "true"]}
              /> Email each message to everyone on this site
            </label>
          </div>
        </section>

        <.theme_options options={@theme_options} prefix="form[form_options]" />

        <div class="save-bar">
          <.link navigate={~p"/#{@site.slug}/forms"} class="btn">Cancel</.link>
          <button type="submit" class="btn btn-primary" data-shortcut="save">Save form</button>
        </div>
      </.form>
      <.theme_options_picker site={@site} />
    </.shell>
    """
  end
end
