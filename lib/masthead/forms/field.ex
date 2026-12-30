defmodule Masthead.Forms.Field do
  @moduledoc "One question on a form."
  use Ecto.Schema
  import Ecto.Changeset

  @types ~w(text email tel textarea select date number checkbox)

  @primary_key false
  embedded_schema do
    field :label, :string
    field :type, :string, default: "text"
    field :required, :boolean, default: false
    # For a select: one choice per line.
    field :options, :string, default: ""
  end

  def types, do: @types

  def changeset(field, attrs) do
    field
    |> cast(attrs, [:label, :type, :required, :options])
    |> validate_required([:label])
    |> validate_length(:label, max: 200)
    |> validate_length(:options, max: 5000)
    |> validate_inclusion(:type, @types)
    |> validate_choices()
  end

  defp validate_choices(changeset) do
    if get_field(changeset, :type) == "select" and choices(apply_changes(changeset)) == [],
      do: add_error(changeset, :options, "give at least one choice"),
      else: changeset
  end

  def choices(%__MODULE__{options: options}) do
    (options || "")
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end
end
