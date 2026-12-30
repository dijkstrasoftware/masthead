defmodule Masthead.Themes.OptionValuesTest do
  use ExUnit.Case, async: true

  alias Masthead.Themes.OptionValues

  @fields [
    %{"key" => "accent", "type" => "color"},
    %{"key" => "wide", "type" => "boolean"},
    %{"key" => "columns", "type" => "number"},
    %{"key" => "style", "type" => "select", "options" => ["dark", "light"]},
    %{"key" => "logo", "type" => "file"},
    %{"key" => "form", "type" => "form"},
    %{"key" => "hero", "type" => "object", "fields" => [%{"key" => "image", "type" => "file"}]},
    %{
      "key" => "links",
      "type" => "list",
      "fields" => [%{"key" => "label", "type" => "string"}, %{"key" => "n", "type" => "number"}]
    }
  ]

  defp merge(changes, stored \\ %{}),
    do: OptionValues.merge(@fields, stored, changes, &find/2)

  defp find("file", 7), do: {:ok, "7"}
  defp find("file", _id), do: {:error, "must be the id of one of the site's uploads"}
  defp find("form", "contact"), do: {:ok, "3"}

  test "stores scalars the way the admin form does, as strings" do
    assert merge(%{"wide" => false, "columns" => 3, "logo" => 7, "accent" => "#fff"}) ==
             {:ok, %{"wide" => "false", "columns" => "3", "logo" => "7", "accent" => "#fff"}}
  end

  test "stores what is picked under the id the site knows it by" do
    assert merge(%{"form" => "contact"}) == {:ok, %{"form" => "3"}}
  end

  test "casts inside objects and lists" do
    assert merge(%{"hero" => %{"image" => 7}, "links" => [%{"label" => "a", "n" => 1.5}]}) ==
             {:ok, %{"hero" => %{"image" => "7"}, "links" => [%{"label" => "a", "n" => "1.5"}]}}
  end

  test "keeps stored values that aren't mentioned, also of another theme; null resets" do
    stored = %{"accent" => "#000", "other_theme" => "x", "style" => "dark"}

    assert merge(%{"style" => "light", "accent" => nil}, stored) ==
             {:ok, %{"other_theme" => "x", "style" => "light"}}
  end

  test "says what is wrong, and where" do
    assert {:error, errors} =
             merge(%{
               "acent" => "#fff",
               "wide" => "maybe",
               "columns" => "many",
               "style" => "blue",
               "logo" => 8,
               "hero" => "big",
               "links" => [%{"label" => "ok"}, %{"lable" => "x"}, "nope"]
             })

    text = Enum.join(errors, "\n")
    assert text =~ "acent: no such field; there are accent, wide"
    assert text =~ "wide: must be true or false"
    assert text =~ "columns: must be a number"
    assert text =~ "style: must be one of dark, light"
    assert text =~ "logo: must be the id of one of the site's uploads"
    assert text =~ "hero: must be an object"
    assert text =~ "links[1].lable: no such field; there are label, n"
    assert text =~ "links[2]: must be an object"
  end
end
