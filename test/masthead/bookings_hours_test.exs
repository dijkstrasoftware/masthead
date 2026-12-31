defmodule Masthead.Bookings.HoursTest do
  use ExUnit.Case, async: true

  alias Masthead.Bookings.Hours

  test "reads hours as people write them" do
    assert Hours.parse("") == {:ok, []}
    assert {:ok, spans} = Hours.parse("13.00 – 17:30, 9-12")
    assert Hours.to_text(spans) == "09:00-12:00, 13:00-17:30"
    assert {:ok, [_, _]} = Hours.parse("9-12, 12-17")
  end

  test "refuses what makes no sense" do
    for text <- ["nine", "9-25", "17-9", "9-9", "9-12, 11-14", "9:00", "9-12-15", nil, 9],
        do: assert(Hours.parse(text) == :error, inspect(text))
  end

  test "starts fit in the hours" do
    {:ok, spans} = Hours.parse("9-10, 13-13:30")

    times = fn minutes ->
      spans |> Hours.starts(~D[2027-01-04], minutes) |> Enum.map(&Calendar.strftime(&1, "%H:%M"))
    end

    assert times.(30) == ~w(09:00 09:30 13:00)
    assert times.(20) == ~w(09:00 09:20 09:40 13:00)
    assert times.(60) == ~w(09:00)
    assert times.(90) == []
  end
end
