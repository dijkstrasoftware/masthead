defmodule Masthead.Repo.Migrations.AddThemeOptionsToFormsAndProducts do
  use Ecto.Migration

  def change do
    alter table(:forms) do
      add :form_options, :map, null: false, default: %{}
    end

    alter table(:products) do
      add :product_options, :map, null: false, default: %{}
    end
  end
end
