defmodule Masthead.Workers.SettleOrder do
  @moduledoc """
  Finds out what became of an order nobody told us about, so that a missed webhook
  neither loses an order nor keeps its stock reserved. Runs once after the time to pay
  is over, and keeps asking for payments that take days to come through.
  """
  use Oban.Worker, queue: :maintenance, max_attempts: 10

  alias Masthead.{Orders, Repo}
  alias Masthead.Shop.Order

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"order_id" => id}}) do
    case Repo.get(Order, id) do
      nil -> :ok
      order -> order |> Orders.refresh() |> next()
    end
  end

  defp next({:ok, :open, _order}), do: {:snooze, 5 * 60}
  defp next({:ok, :processing, _order}), do: {:snooze, 6 * 60 * 60}
  defp next({:ok, _status, _order}), do: :ok
  defp next({:error, reason}), do: {:error, reason}
end
