defmodule Masthead.Bookings.Hours do
  @moduledoc ~S"""
  Opening hours as people write them, `"9:00-12:00, 13:00-17:00"`, and the times in them
  at which something can start. All of it by the clock on the wall.
  """

  @doc ~S|`"9-12, 13:00 - 17:30"` -> `{:ok, [{~T[09:00:00], ~T[12:00:00]}, …]}`; nothing is closed.|
  def parse(text) when is_binary(text) do
    spans = text |> String.split(",", trim: true) |> Enum.map(&String.trim/1)
    spans = spans |> Enum.reject(&(&1 == "")) |> Enum.map(&span/1)

    if :error in spans or overlapping?(spans),
      do: :error,
      else: {:ok, Enum.sort(spans, &earlier?/2)}
  end

  def parse(_other), do: :error

  defp span(text) do
    with [_, from, until] <- Regex.run(~r/^([\d:.]+)\s*[-–]\s*([\d:.]+)$/u, text),
         {:ok, from} <- time(from),
         {:ok, until} <- time(until),
         true <- Time.before?(from, until) do
      {from, until}
    else
      _ -> :error
    end
  end

  defp time(text) do
    case Regex.run(~r/^(\d{1,2})(?:[:.](\d\d))?$/, text) do
      [_, hour] -> Time.new(String.to_integer(hour), 0, 0)
      [_, hour, minute] -> Time.new(String.to_integer(hour), String.to_integer(minute), 0)
      nil -> :error
    end
  end

  defp earlier?({a, _}, {b, _}), do: Time.compare(a, b) != :gt

  defp overlapping?(spans) do
    if :error in spans do
      false
    else
      spans
      |> Enum.sort(&earlier?/2)
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.any?(fn [{_, until}, {from, _}] -> Time.before?(from, until) end)
    end
  end

  @doc "The other way around, tidied: `09:00-12:00, 13:00-17:00`."
  def to_text(spans), do: Enum.map_join(spans, ", ", fn {a, b} -> "#{short(a)}-#{short(b)}" end)

  defp short(time), do: Calendar.strftime(time, "%H:%M")

  @doc "When something of `minutes` can start on `date`: every half hour, or closer for short ones."
  def starts(spans, date, minutes) do
    for {from, until} <- spans,
        offset <- 0..(Time.diff(until, from, :minute) - minutes)//min(minutes, 30),
        do: date |> NaiveDateTime.new!(from) |> NaiveDateTime.add(offset, :minute)
  end
end
