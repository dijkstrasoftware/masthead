defmodule Masthead.Themes.FieldResolver do
  @moduledoc """
  Turns the stored values of a theme's fields into what a v2 template gets: a `file` is
  stored as an upload's id and becomes its URL, and a `form` or `product` becomes the
  thing itself (`Masthead.Themes.ModulePresenter`).

  `context` is the one of `ModulePresenter.context/4`.
  """
  alias Masthead.Themes.{ModulePresenter, RenderCache, Support}
  alias Masthead.Uploads

  @module_types Support.types()

  @doc "Resolves `values`, which are merged with the defaults already, at any depth."
  def resolve(values, fields, context) when is_map(values) and is_list(fields),
    do: Enum.reduce(fields, values, &resolve_field(&1, &2, context))

  def resolve(values, _fields, _context), do: values

  defp resolve_field(%{key: key} = field, values, context) do
    case values do
      %{^key => value} -> Map.put(values, key, value(field, value, context))
      _ -> values
    end
  end

  defp value(%{type: "object", fields: fields}, value, context),
    do: resolve(value, fields, context)

  defp value(%{type: "list", fields: fields}, items, context) when is_list(items),
    do: Enum.map(items, &resolve(&1, fields, context))

  defp value(%{type: "file"}, value, context), do: upload_url(id(value), context.site)

  defp value(%{type: type}, value, context) when type in @module_types,
    do: ModulePresenter.chosen(type, value, context)

  defp value(_field, value, _context), do: value

  defp upload_url(nil, _site), do: ""

  defp upload_url(id, site) do
    RenderCache.fetch({:upload, id}, fn -> site.id |> Uploads.get_upload(id) |> url() end)
  end

  defp url(nil), do: ""
  defp url(upload), do: Uploads.url(upload)

  @doc "A stored id as a number, or nil."
  def id(value) when is_binary(value) do
    case Integer.parse(value) do
      {id, ""} when id in 1..9_223_372_036_854_775_807//1 -> id
      _ -> nil
    end
  end

  def id(_value), do: nil
end
