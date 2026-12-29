defmodule Masthead.Modules.Event do
  @moduledoc "One change in a site's module. Append-only history, like `Masthead.Licenses.Event`."
  use Ecto.Schema

  schema "site_module_events" do
    belongs_to :site, Masthead.Sites.Site
    field :module, :string
    field :kind, :string
    field :plan, :string
    field :amount_cents, :integer
    field :currency, :string
    field :expires_at, :utc_datetime
    field :occurred_at, :utc_datetime
  end
end
