defmodule Masthead.Themes.OptionValues do
  @moduledoc """
  Checks values given for schema-declared fields (theme tokens, page options,
  post options) and casts them to the form they are stored in: the one the admin
  forms produce, where every scalar is a string.

  The admin forms can only submit what they rendered. A caller sending JSON (the
  CLI, `Masthead.CLI.Tools`) can send anything, and the renderer quietly ignores
  what it doesn't know, so here a wrong key or type is an error that says what is
  allowed.

  Fields come normalized or straight off the persisted manifest (string keys).
  """

  alias Masthead.Themes.Support

  @found_types ["file" | Support.types()]

  @doc """
  Merges `changes` into the `stored` values. Each key given replaces that field's
  whole value, `nil` puts it back on the theme's default, and stored keys that
  aren't mentioned stay. `find` says what the site has: `find.(type, value)`, for a field
  that picks a file or something of a module, answers the value to store, or an error that
  says what it should be.

  Returns `{:ok, values}` or `{:error, [message]}`.
  """
  def merge(fields, stored, changes, find) when is_map(changes) and is_function(find, 2) do
    {values, errors} =
      Enum.reduce(changes, {stored || %{}, []}, fn {key, value}, {values, errors} ->
        case cast_key(fields, key, value, find) do
          {:ok, nil} -> {Map.delete(values, key), errors}
          {:ok, cast} -> {Map.put(values, key, cast), errors}
          {:error, messages} -> {values, errors ++ messages}
        end
      end)

    if errors == [], do: {:ok, values}, else: {:error, errors}
  end

  def merge(_fields, _stored, _changes, _find), do: {:error, ["must be an object"]}

  defp cast_key(fields, key, value, find) do
    case Enum.find(fields, &(&1["key"] == key)) do
      nil -> {:error, ["#{key}: no such field; #{known(fields)}"]}
      field -> cast(field, value, key, find)
    end
  end

  defp known([]), do: "there are none here"
  defp known(fields), do: "there are " <> Enum.map_join(fields, ", ", & &1["key"])

  defp cast(_field, value, _path, _find) when value in [nil, ""], do: {:ok, nil}

  defp cast(%{"type" => "object"} = field, value, path, find) when is_map(value),
    do: cast_group(field["fields"] || [], value, path, find)

  defp cast(%{"type" => "object"}, _value, path, _find),
    do: {:error, ["#{path}: must be an object"]}

  defp cast(%{"type" => "list"} = field, items, path, find) when is_list(items) do
    items
    |> Enum.with_index()
    |> Enum.map(fn
      {item, i} when is_map(item) ->
        cast_group(field["fields"] || [], item, "#{path}[#{i}]", find)

      {_item, i} ->
        {:error, ["#{path}[#{i}]: must be an object"]}
    end)
    |> collect()
  end

  defp cast(%{"type" => "list"}, _value, path, _find),
    do: {:error, ["#{path}: must be a list of objects"]}

  defp cast(%{"type" => "boolean"}, value, _path, _find)
       when value in [true, false, "true", "false"],
       do: {:ok, to_string(value)}

  defp cast(%{"type" => "boolean"}, _value, path, _find),
    do: {:error, ["#{path}: must be true or false"]}

  defp cast(%{"type" => "number"}, value, _path, _find) when is_number(value),
    do: {:ok, to_string(value)}

  defp cast(%{"type" => "number"}, value, path, _find) do
    if is_binary(value) and match?({_, ""}, Float.parse(value)),
      do: {:ok, value},
      else: {:error, ["#{path}: must be a number"]}
  end

  defp cast(%{"type" => "select"} = field, value, path, _find) do
    options = field["options"] || []

    if value in options,
      do: {:ok, value},
      else: {:error, ["#{path}: must be one of #{Enum.map_join(options, ", ", &to_string/1)}"]}
  end

  defp cast(%{"type" => type}, value, path, find) when type in @found_types do
    with {:error, message} <- find.(type, value), do: {:error, ["#{path}: #{message}"]}
  end

  defp cast(_text, value, _path, _find) when is_binary(value), do: {:ok, value}
  defp cast(_text, value, _path, _find) when is_number(value), do: {:ok, to_string(value)}
  defp cast(_text, _value, path, _find), do: {:error, ["#{path}: must be text"]}

  # The nested fields of one object, or of one item of a list.
  defp cast_group(fields, values, path, find) do
    case merge(fields, %{}, values, find) do
      {:ok, cast} -> {:ok, cast}
      {:error, messages} -> {:error, Enum.map(messages, &"#{path}.#{&1}")}
    end
  end

  defp collect(results) do
    case for {:error, messages} <- results, message <- messages, do: message do
      [] -> {:ok, for({:ok, value} <- results, do: value)}
      messages -> {:error, messages}
    end
  end
end
