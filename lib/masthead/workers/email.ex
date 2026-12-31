defmodule Masthead.Workers.Email do
  @moduledoc """
  Delivers one transactional email. Built and enqueued by
  `Masthead.Accounts.UserNotifier`; runs on the `:mailers` queue so a flaky
  provider response is retried rather than dropping a confirmation or
  password-reset email.

  `args` carries the rendered email so the job is self-contained:
  `to`, `subject`, `text_body`, `html_body`; and for mail on behalf of a site
  `from_name` and `reply_to`.
  """
  use Oban.Worker, queue: :mailers, max_attempts: 5

  import Swoosh.Email

  alias Masthead.Mailer

  @impl Oban.Worker
  def perform(%Oban.Job{
        args:
          %{
            "to" => to,
            "subject" => subject,
            "text_body" => text_body,
            "html_body" => html_body
          } = args
      }) do
    new()
    |> to(to)
    |> from(sender(args["from_name"]))
    |> subject(subject)
    |> text_body(text_body)
    |> html_body(html_body)
    |> reply(args["reply_to"])
    |> Mailer.deliver()
    |> case do
      {:ok, _meta} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp sender(nil), do: Mailer.from()
  defp sender(name), do: put_elem(Mailer.from(), 0, name)

  defp reply(email, nil), do: email
  defp reply(email, address), do: reply_to(email, address)
end
