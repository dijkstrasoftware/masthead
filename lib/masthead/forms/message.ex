defmodule Masthead.Forms.Message do
  @moduledoc """
  What one visitor sent. `answers` keeps each question's label beside its answer,
  so a message still reads right after the form changed.
  """
  use Ecto.Schema

  schema "form_messages" do
    belongs_to :form, Masthead.Forms.Form
    field :answers, {:array, :map}, default: []
    # Changes every day and can't be traced back; only limits how much one
    # visitor sends.
    field :sender_hash, :binary
    field :read_at, :utc_datetime
    timestamps(type: :utc_datetime, updated_at: false)
  end
end
