defmodule Masthead.Themes.Support do
  @moduledoc """
  Which modules (`Masthead.Modules`) a theme can show.

  A theme lists them in its manifest under `modules`, and then has to bring the templates
  that belong to them. A module only works on a site whose theme supports it, so a module
  can't be turned on without such a theme, and such a theme can't be left while the module
  is on. `check_module/2` and `check_theme/2` are the two halves of that rule; whatever
  turns a module on or gives a site a theme asks them.
  """
  import Ecto.Query

  alias Masthead.{Modules, Repo}
  alias Masthead.Sites.Site
  alias Masthead.Themes
  alias Masthead.Themes.Theme

  # `types` are the field types with which a theme lets the owner pick something of the
  # module; `options` the field list a theme can add to each of the module's things.
  @modules [
    %{key: "forms", templates: ~w(form), types: ~w(form), options: "form_options"},
    %{
      key: "products",
      templates: ~w(products product),
      types: ~w(product products),
      options: "product_options"
    },
    %{key: "ecommerce", templates: ~w(cart order), types: [], options: nil},
    %{
      key: "bookings",
      templates: ~w(services times booking_form booking),
      types: ~w(service),
      options: "service_options"
    }
  ]

  @keys Enum.map(@modules, & &1.key)
  @types Enum.flat_map(@modules, & &1.types)

  # ---- what belongs to a module ----

  @doc "The modules a manifest can list."
  def keys, do: @keys

  @doc "The field types that need a module."
  def types, do: @types

  @doc "The module a field type needs, or nil for a type every theme has."
  def module_for_type(type), do: key_where(&(type in &1.types))

  @doc "The modules a field needs: that of its type, and the one it names itself."
  def field_modules(type, module),
    do: Enum.uniq(for key <- [module_for_type(type), module], key != nil, do: key)

  @doc "The field lists that need a module, with that module."
  def options, do: for(%{options: name, key: key} when name != nil <- @modules, do: {name, key})

  @doc "The templates a theme with these modules has to have."
  def templates(keys),
    do: for(%{key: key} = module <- @modules, key in keys, do: module.templates) |> List.flatten()

  @doc "The module a template belongs to, or nil for one that every theme has."
  def module_for_template(name), do: key_where(&(name in &1.templates))

  defp key_where(fun) do
    case Enum.find(@modules, fun) do
      nil -> nil
      module -> module.key
    end
  end

  # ---- what a theme supports ----

  @doc "The modules a theme supports, by key."
  def supported(%Theme{manifest: manifest}) do
    case manifest["modules"] || manifest[:modules] do
      keys when is_list(keys) -> keys
      _ -> []
    end
  end

  def supported(nil), do: []

  @doc "Whether a theme supports all of `keys`."
  def supports?(theme, keys), do: keys -- supported(theme) == []

  @doc "Narrows a query of themes to those that support module `key`."
  def supporting(query, key) when key in @keys,
    do: from(t in query, where: fragment("? -> 'modules' \\? ?", t.manifest, ^key))

  def supporting(query, _key), do: query

  @doc "Whether visitors of `site` see module `key`: it is on, and the theme has a place for it."
  def shown?(%Site{} = site, key), do: Modules.on?(site, key) and key in supported(theme(site))

  @doc "Whether the theme of `site` has a place for module `key`, on or off."
  def supports_module?(%Site{} = site, key), do: key in supported(theme(site))

  @doc "The modules that are on, but that the site's theme doesn't show."
  def hidden(%Site{} = site), do: missing(site, theme(site))

  defp theme(%Site{theme_id: id}), do: Themes.get_theme(id)

  # ---- the rule ----

  @doc "The modules `site` has on that `theme` doesn't support, as catalogue entries."
  def missing(%Site{} = site, theme) do
    supported = supported(theme)
    Enum.reject(Modules.list_on(site), &(&1.key in supported))
  end

  @doc "`:ok`, or why `site` can't change to `theme`."
  def check_theme(%Site{} = site, %Theme{} = theme) do
    case missing(site, theme) do
      [] ->
        :ok

      modules ->
        {:error,
         "The theme #{theme.name} doesn't support #{names(modules)}, which this site uses. " <>
           "Choose a theme that does, or turn #{it(modules)} off first."}
    end
  end

  @doc "`:ok`, or why module `key` can't be turned on with the theme `site` has."
  def check_module(%Site{} = site, key) do
    theme = theme(site)

    if supports?(theme, [key | Modules.included(key)]),
      do: :ok,
      else:
        {:error,
         "The theme #{theme.name} doesn't support #{Modules.get(key).name}. " <>
           "Choose a theme that does first."}
  end

  @doc """
  How many sites use `theme` with a module on that isn't among `keys`, the modules its next
  version supports. Such a version would take something off those sites.
  """
  def sites_losing(%Theme{} = theme, keys) do
    dropped = supported(theme) -- keys
    if dropped == [], do: 0, else: theme |> live_sites() |> Enum.count(&uses?(&1, dropped))
  end

  defp live_sites(theme),
    do: Repo.all(from s in Site, where: s.theme_id == ^theme.id and is_nil(s.deleted_at))

  defp uses?(site, keys), do: Enum.any?(keys, &Modules.on?(site, &1))

  @doc ~S|"Forms", "Forms and Products", "Forms, Products and Ecommerce".|
  def names(modules) do
    case Enum.map(modules, & &1.name) do
      [name] -> name
      names -> Enum.join(Enum.drop(names, -1), ", ") <> " and " <> List.last(names)
    end
  end

  defp it([_module]), do: "it"
  defp it(_modules), do: "them"
end
