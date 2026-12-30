defmodule Masthead.Themes.Messages do
  @moduledoc """
  What Masthead itself says to visitors about modules, such as "Please fill this in.".

  A theme can say it differently, and let the site's owner change it: with an `object`
  token named like one of the groups here, with fields named like its messages. What a
  theme doesn't declare is said in English, as below.

  `{name}` and `{count}` in a text are filled in.
  """

  @groups %{
    "booking_texts" => %{
      "services_title" => "Book an appointment",
      "booking_title" => "Your appointment",
      "name" => "Name",
      "email_label" => "Email",
      "phone" => "Phone",
      "note" => "Anything we should know?",
      "weekdays" => "Monday, Tuesday, Wednesday, Thursday, Friday, Saturday, Sunday",
      "months" =>
        "January, February, March, April, May, June, July, August, September, October, " <>
          "November, December",
      "taken" => "Sorry, that time isn't free any more. Please choose another.",
      "check_details" => "Please check your details and book again.",
      "check_fields" => "Please check the marked fields.",
      "too_many_bookings" =>
        "You have made several appointments today. Please get in touch instead.",
      "required" => "Please fill this in.",
      "email" => "This doesn't look like an email address.",
      "too_long" => "This is too long."
    },
    "form_texts" => %{
      "required" => "Please fill this in.",
      "too_long" => "This is too long.",
      "email" => "This doesn't look like an email address.",
      "number" => "This should be a number.",
      "date" => "This isn't a date.",
      "choice" => "Please choose one of the options.",
      "check_fields" => "Please check the marked fields.",
      "try_again" => "Please check your message and send it again.",
      "too_many" => "You have sent several messages already. Please wait a few minutes.",
      "no_room" =>
        "This form can't take messages right now. Please try again next month, " <>
          "or get in touch another way."
    },
    "product_texts" => %{
      "products_title" => "Products",
      "sold_out" => "Sold out"
    },
    "shop_texts" => %{
      "cart_title" => "Your cart",
      "order_title" => "Order {count}",
      "empty" => "Your cart is empty.",
      "closed" => "This shop is closed at the moment.",
      "only_left" => "Only {count} left",
      "problem" => "{name}: {problem}",
      "choose_delivery" => "Choose how you want to receive your order.",
      "too_many_orders" => "You have several unpaid orders. Please try again in half an hour.",
      "payment_failed" => "Paying doesn't work at the moment. Please try again later."
    }
  }

  # Forms and bookings share a few. Those are about a form, unless a group is named.
  @groups_by_code for {group, texts} <- @groups,
                      {code, _text} <- texts,
                      into: %{},
                      do: {code, group}

  @doc "Every group with its messages in English."
  def groups, do: @groups

  @doc """
  The text of a message, as the theme's `tokens` have it. A message is a code, or
  `{code, values}`; nil stays nil. `group` is only needed for one that is in several.
  """
  def text(tokens, message, group \\ nil)
  def text(_tokens, nil, _group), do: nil
  def text(tokens, code, group) when is_binary(code), do: text(tokens, {code, %{}}, group)

  def text(tokens, {code, values}, group) do
    group = group || Map.fetch!(@groups_by_code, code)
    (chosen(tokens[group], code) || @groups[group][code]) |> fill(tokens, values)
  end

  defp chosen(%{} = texts, code), do: given(texts[code])
  defp chosen(_not_declared, _code), do: nil

  defp given(text) when text in [nil, ""], do: nil
  defp given(text), do: to_string(text)

  defp fill(text, tokens, values) do
    Enum.reduce(values, text, fn {name, value}, text ->
      String.replace(text, "{#{name}}", value(tokens, value))
    end)
  end

  # A message can have another one in it.
  defp value(tokens, {_code, %{}} = message), do: text(tokens, message)
  defp value(_tokens, value), do: to_string(value)
end
