defmodule Masthead.Themes.RenderCache do
  @moduledoc """
  Remembers what was looked up while one page is rendered, so that a template can use the
  same product or file twice. It is emptied at the start of each page, because a process
  can render more than one.
  """

  @doc "Forgets everything."
  def reset, do: Process.put(__MODULE__, %{})

  @doc "What `fun` answers, asked once per `key`."
  def fetch(key, fun) do
    case Process.get(__MODULE__, %{}) do
      %{^key => value} -> value
      _ -> remember(key, fun.())
    end
  end

  # `fun` may have remembered things itself, so the cache is read again.
  defp remember(key, value) do
    Process.put(__MODULE__, Map.put(Process.get(__MODULE__, %{}), key, value))
    value
  end
end
