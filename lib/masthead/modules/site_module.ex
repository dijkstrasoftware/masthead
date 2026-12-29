defmodule Masthead.Modules.SiteModule do
  @moduledoc """
  One module on one site. The row outlives the module being switched off, so
  its settings are still there when the owner comes back.
  """
  use Ecto.Schema

  schema "site_modules" do
    belongs_to :site, Masthead.Sites.Site
    field :module, :string
    # "active" | "canceling" | "past_due" | "canceled"
    field :status, :string
    field :plan, :string
    field :expires_at, :utc_datetime
    # The subscription this is a line on; nil when it won't be billed again.
    field :subscription_id, :string
    field :settings, :map, default: %{}
    timestamps(type: :utc_datetime)
  end
end
