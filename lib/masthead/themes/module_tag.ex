defmodule Masthead.Themes.ModuleTag do
  @moduledoc """
  The tags around a form that a visitor sends, for themes with `render_version` v2:

      {% form page.page_options.contact_form, class: "contact" %}
        … inputs and a button, all of them the theme's …
      {% endform %}

  Masthead writes the `<form>` itself, with where it goes and the hidden inputs that make
  it work. Everything inside is up to the theme. Within the tag the thing itself goes by
  a fixed name, such as `form`.

  The value has to be one that `Masthead.Themes.ModulePresenter` made, because that says
  what can be done with it. Of a product that can't be bought, or a form that is gone,
  nothing is shown.
  """
  @behaviour Solid.Tag

  alias Solid.{Argument, Lexer, Parser}

  # Per tag, the name of the thing inside it.
  @names %{
    "form" => "form",
    "add_to_cart" => "product",
    "update_cart" => "cart",
    "checkout" => "cart",
    "book" => "booking",
    "cancel_booking" => "booking"
  }
  # `about` is what a message is about, such as a product.
  @attributes %{"form" => ~w(class id about)}

  @enforce_keys [:loc, :tag, :name, :argument, :attributes, :body]
  defstruct [:loc, :tag, :name, :argument, :attributes, :body]

  @doc "Liquid's own tags and these."
  def tags, do: Map.merge(Solid.Tag.default_tags(), Map.new(@names, &{elem(&1, 0), __MODULE__}))

  @impl true
  def parse(tag, loc, context) do
    with {:ok, tokens, context} <- Lexer.tokenize_tag_end(context),
         {:ok, argument, tokens} <- Argument.parse(tokens),
         {:ok, attributes} <- attributes(tokens, tag, %{}),
         {:ok, body, _tag, _tokens, context} <-
           Parser.parse_until(context, "end" <> tag, "Expected end#{tag}") do
      parsed = %__MODULE__{
        loc: loc,
        tag: tag,
        name: @names[tag],
        argument: argument,
        attributes: attributes,
        body: body
      }

      {:ok, parsed, context}
    end
  end

  defp attributes([{:end, _}], _tag, found), do: {:ok, found}
  defp attributes([{:comma, _} | rest], tag, found), do: attributes(rest, tag, found)

  defp attributes([{:identifier, loc, name}, {:colon, _} | rest], tag, found) do
    allowed = Map.get(@attributes, tag, ~w(class id))

    if name in allowed,
      do: attribute(name, Argument.parse(rest), tag, found),
      else: {:error, "#{tag} takes #{Enum.join(allowed, ", ")}, not #{name}", loc}
  end

  defp attributes(tokens, tag, _found),
    do: {:error, "Expected attributes of #{tag}, such as class: \"…\"", Parser.meta_head(tokens)}

  defp attribute(name, {:ok, value, rest}, tag, found),
    do: attributes(rest, tag, Map.put(found, name, value))

  defp attribute(_name, error, _tag, _found), do: error

  defimpl Solid.Renderable do
    def render(tag, context, options) do
      {:ok, thing, context} = Argument.get(tag.argument, context, [], options)

      case wrapper(thing, tag.tag) do
        nil -> {[], context}
        wrapper -> wrap(tag, thing, wrapper, context, options)
      end
    end

    defp wrapper(%{wrappers: wrappers}, tag), do: wrappers[tag]
    defp wrapper(_other, _tag), do: nil

    defp wrap(tag, thing, wrapper, context, options) do
      {attributes, context} = values(tag.attributes, context, options)
      outer = context.iteration_vars
      inside = %{context | iteration_vars: Map.put(outer, tag.name, thing)}
      {body, inside} = Solid.render(tag.body, inside, options)

      {[open(wrapper, attributes), body, "</form>"], %{inside | iteration_vars: outer}}
    end

    defp values(attributes, context, options) do
      Enum.reduce(attributes, {%{}, context}, fn {name, argument}, {values, context} ->
        {:ok, value, context} = Argument.get(argument, context, [], options)
        {Map.put(values, name, to_string(value)), context}
      end)
    end

    defp open(wrapper, attributes) do
      {about, attributes} = Map.pop(attributes, "about", "")
      hidden = if about == "", do: wrapper.hidden, else: Map.put(wrapper.hidden, "about", about)

      [
        ~s(<form method="post" action="),
        escape(wrapper.action),
        ~s("),
        Enum.map(attributes, fn {name, value} -> [" ", name, ~s(="), escape(value), ~s(")] end),
        ">",
        Enum.map(hidden, &hidden/1),
        if(wrapper[:trap], do: trap(), else: [])
      ]
    end

    defp hidden({name, value}),
      do: [~s(<input type="hidden" name="), name, ~s(" value="), escape(value), ~s(">)]

    # Only a bot fills this in.
    defp trap do
      ~s(<div style="position:absolute;left:-9999px" aria-hidden="true"><label>Leave this empty) <>
        ~s(<input type="text" name="website" tabindex="-1" autocomplete="off"></label></div>)
    end

    defp escape(value), do: value |> to_string() |> Solid.HTML.html_escape()
  end

  defimpl Solid.Block do
    def blank?(_tag), do: false
  end
end
