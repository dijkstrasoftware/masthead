defmodule Masthead.Forms.Form do
  @moduledoc "A form on a site, with its fields in the order visitors see them."
  use Ecto.Schema
  import Ecto.Changeset
  import Masthead.Content.ChangesetHelpers, only: [ensure_slug: 2, normalize_options: 2]

  alias Masthead.Forms.Field

  @max_fields 30

  schema "forms" do
    belongs_to :site, Masthead.Sites.Site
    field :name, :string
    field :slug, :string
    field :intro, :string, default: ""
    field :button_label, :string, default: "Send"
    field :success_message, :string, default: "Thank you, your message was sent."
    field :notify, :boolean, default: true
    # Values for the `form_options` the site's theme declares.
    field :form_options, :map, default: %{}
    field :message_count, :integer, virtual: true, default: 0
    field :unread_count, :integer, virtual: true, default: 0
    embeds_many :fields, Field, on_replace: :delete
    timestamps(type: :utc_datetime)
  end

  def changeset(form, attrs) do
    form
    |> cast(
      attrs,
      [:name, :slug, :intro, :button_label, :success_message, :notify, :form_options],
      empty_values: []
    )
    |> normalize_options(:form_options)
    |> update_change(:intro, &(&1 || ""))
    |> validate_required([:name, :button_label, :success_message, :notify])
    |> validate_length(:name, max: 100)
    |> validate_length(:intro, max: 2000)
    |> validate_length(:button_label, max: 60)
    |> validate_length(:success_message, max: 1000)
    |> ensure_slug(:name)
    |> validate_required([:slug])
    |> validate_format(:slug, ~r/^[a-z0-9]([a-z0-9-]{0,80}[a-z0-9])?$/,
      message: "lowercase letters, numbers, hyphens"
    )
    |> cast_embed(:fields, sort_param: :fields_sort, drop_param: :fields_drop)
    |> require_fields()
    |> validate_length(:fields,
      max: @max_fields,
      message: "a form can have #{@max_fields} fields"
    )
    |> unique_constraint(:slug,
      name: :forms_site_id_slug_index,
      message: "another form has this address"
    )
  end

  # Not `validate_length`, which skips a new form whose fields were never set.
  defp require_fields(changeset) do
    if get_field(changeset, :fields) == [],
      do: add_error(changeset, :fields, "add at least one field"),
      else: changeset
  end
end
