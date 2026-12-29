defmodule Masthead.Repo.Migrations.AddCliLoginsToUsersTokens do
  use Ecto.Migration

  def change do
    alter table(:users_tokens) do
      # Set on "cli_code" rows only: the PKCE challenge the code is bound to.
      add :code_challenge, :string
      # Set on "cli" rows only: which computer logged in, and when it last called.
      add :device, :string
      add :last_used_at, :utc_datetime
    end
  end
end
