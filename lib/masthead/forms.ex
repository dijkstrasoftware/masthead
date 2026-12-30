defmodule Masthead.Forms do
  @moduledoc """
  The Forms module: a site's forms and the messages visitors send with them.

  Free up to `free_limit/0` messages a month per site; a site license lifts it.
  Whether the module is on is the caller's question (`Masthead.Modules.on?/2`):
  owners can read and delete messages also when it is off.
  """
  import Ecto.Query

  alias Masthead.Accounts.{User, UserNotifier}
  alias Masthead.Forms.{Field, Form, Message}
  alias Masthead.{Licenses, Modules, Repo, Sites}
  alias Masthead.Sites.Site

  @free_limit 50
  @max_answer 5000
  # Per visitor and form.
  @burst 5
  @burst_minutes 10

  def free_limit, do: @free_limit

  # ---- forms ----

  def list_forms(site_id) do
    Repo.all(
      from f in Form,
        where: f.site_id == ^site_id,
        left_join: m in Message,
        on: m.form_id == f.id,
        group_by: f.id,
        order_by: f.name,
        select_merge: %{
          message_count: count(m.id),
          unread_count: count(m.id) |> filter(is_nil(m.read_at))
        }
    )
  end

  def get_form!(site_id, id), do: Repo.get_by!(Form, site_id: site_id, id: id)
  def get_form(site_id, id), do: Repo.get_by(Form, site_id: site_id, id: id)
  def get_form_by_slug(site_id, slug), do: Repo.get_by(Form, site_id: site_id, slug: slug)
  def change_form(form, attrs \\ %{}), do: Form.changeset(form, attrs)

  @doc "A new form as most sites need it: name, email and message."
  def starter do
    %Form{
      name: "Contact",
      fields: [
        %Field{label: "Name", type: "text", required: true},
        %Field{label: "Email", type: "email", required: true},
        %Field{label: "Message", type: "textarea", required: true}
      ]
    }
  end

  def create_form(%Site{id: site_id}, attrs),
    do: %Form{site_id: site_id} |> Form.changeset(attrs) |> Repo.insert()

  def update_form(%Form{} = form, attrs), do: form |> Form.changeset(attrs) |> Repo.update()
  def delete_form(%Form{} = form), do: Repo.delete(form)

  # ---- the token ----

  @token_salt "module-form"
  @min_seconds 2
  @max_seconds 60 * 60 * 24

  @doc """
  Goes along hidden in a form on the site, and says when it was shown: a form sent within a
  moment wasn't filled in by a person, and one without a token didn't come from the site.
  Bookings use it too, with an id of their own kind.
  """
  def token(%{id: id}),
    do: Phoenix.Token.sign(MastheadWeb.Endpoint, @token_salt, {id, now()})

  def valid_token?(%{id: id}, token) do
    case Phoenix.Token.verify(MastheadWeb.Endpoint, @token_salt, token, max_age: @max_seconds) do
      {:ok, {^id, shown_at}} -> now() - shown_at >= @min_seconds
      _ -> false
    end
  end

  defp now, do: System.system_time(:second)

  # ---- messages ----

  def list_messages(%Form{id: id}) do
    Repo.all(from m in Message, where: m.form_id == ^id, order_by: [desc: m.id])
  end

  def get_message!(%Form{id: form_id}, id), do: Repo.get_by!(Message, form_id: form_id, id: id)

  @doc "The ids of the messages just before and after this one, or nil."
  def neighbours(%Message{} = message) do
    others = from m in Message, where: m.form_id == ^message.form_id
    older = from m in others, where: m.id < ^message.id, select: max(m.id)
    newer = from m in others, where: m.id > ^message.id, select: min(m.id)
    %{older: Repo.one(older), newer: Repo.one(newer)}
  end

  def mark_read(%Message{read_at: nil} = message),
    do: message |> Ecto.Changeset.change(read_at: DateTime.utc_now(:second)) |> Repo.update!()

  def mark_read(message), do: message

  @doc """
  A message in short: who it is `from` (the first answer), their `email`, and the
  longest of the other answers as a `preview`. Forms have no fixed fields, so this
  is a guess that suits most of them.
  """
  def summary(%Message{answers: answers}) do
    values = for %{"label" => label, "value" => value} <- answers, label != "About", do: value
    given = Enum.reject(values, &(&1 == ""))
    from = List.first(given, "No name")
    email = Enum.find(given, &email?/1)
    rest = given -- [from, email]

    %{from: from, email: email, preview: Enum.max_by(rest, &String.length/1, fn -> "" end)}
  end

  def delete_message(%Form{id: form_id}, id) do
    Repo.delete_all(from m in Message, where: m.form_id == ^form_id and m.id == ^id)
    :ok
  end

  def delete_messages(%Form{id: form_id}) do
    Repo.delete_all(from m in Message, where: m.form_id == ^form_id)
    :ok
  end

  @doc "Messages left this month, or `:unlimited`."
  def messages_left(%Site{} = site) do
    if Licenses.paid?(site),
      do: :unlimited,
      else: max(@free_limit - Modules.uses_this_month(site, "forms"), 0)
  end

  @doc """
  Takes in a visitor's answers, keyed `"f0"`, `"f1"`… by the field's place.

  `{:error, errors}` has a message per key, as `Masthead.Themes.Messages` takes them.
  `{:error, :full}` means the month's
  limit is reached, `{:error, :too_many}` that this visitor sent a lot already.
  `about` is what the visitor came from, such as a product.
  """
  def submit(%Site{} = site, %Form{} = form, params, opts \\ []) do
    sender = opts[:sender_hash]
    answers = answers(form, params)

    errors =
      for {key, _field, _value, error} <- answers, error != nil, into: %{}, do: {key, error}

    cond do
      errors != %{} -> {:error, errors}
      busy?(form, sender) -> {:error, :too_many}
      not room?(site) -> {:error, :full}
      true -> {:ok, store(site, form, answers, opts[:about], sender)}
    end
  end

  defp answers(form, params) do
    for {field, index} <- Enum.with_index(form.fields) do
      key = "f#{index}"
      value = clean(params[key])
      {key, field, value, error(field, value)}
    end
  end

  defp clean(value) when is_binary(value),
    do: value |> String.replace("\0", "") |> String.trim()

  defp clean(_value), do: ""

  defp error(%Field{required: true}, ""), do: "required"
  defp error(_field, ""), do: nil

  defp error(field, value) do
    cond do
      String.length(value) > @max_answer -> "too_long"
      valid?(field, value) -> nil
      true -> invalid(field.type)
    end
  end

  defp valid?(%Field{type: "email"}, value), do: email?(value)
  defp valid?(%Field{type: "select"} = field, value), do: value in Field.choices(field)
  defp valid?(%Field{type: "date"}, value), do: match?({:ok, _date}, Date.from_iso8601(value))
  defp valid?(%Field{type: "number"}, value), do: match?({_number, ""}, Float.parse(value))
  defp valid?(%Field{type: "checkbox"}, value), do: value == "Yes"
  defp valid?(_field, _value), do: true

  defp email?(value), do: value =~ ~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/

  defp invalid("email"), do: "email"
  defp invalid("number"), do: "number"
  defp invalid("date"), do: "date"
  defp invalid(_type), do: "choice"

  defp busy?(_form, nil), do: false

  defp busy?(form, sender) do
    since = DateTime.add(DateTime.utc_now(), -@burst_minutes, :minute)

    query =
      from m in Message,
        where: m.form_id == ^form.id and m.sender_hash == ^sender and m.inserted_at > ^since

    Repo.aggregate(query, :count) >= @burst
  end

  # Counted before it is stored, so two messages at once can't share the last place.
  defp room?(site) do
    count = Modules.count_use(site, "forms")
    limited? = not Licenses.paid?(site)
    if limited? and count == @free_limit, do: tell_limit(site)
    not limited? or count <= @free_limit
  end

  defp store(site, form, answers, about, sender) do
    message =
      Repo.insert!(%Message{
        form_id: form.id,
        answers: about(about) ++ Enum.map(answers, &stored/1),
        sender_hash: sender
      })

    if form.notify, do: notify(site, form, message)
    message
  end

  defp about(about) when is_binary(about) and about != "",
    do: [%{"label" => "About", "value" => String.slice(about, 0, 200)}]

  defp about(_none), do: []

  defp stored({_key, %Field{type: "checkbox", label: label}, "", _error}),
    do: %{"label" => label, "value" => "No"}

  defp stored({_key, field, value, _error}), do: %{"label" => field.label, "value" => value}

  defp notify(site, form, message) do
    for member <- reachable_members(site),
        do: UserNotifier.deliver_form_message(member, site, form, message.answers)
  end

  defp tell_limit(site) do
    for member <- reachable_members(site),
        do: UserNotifier.deliver_form_limit(member, site, @free_limit)
  end

  defp reachable_members(site),
    do: site |> Sites.list_members() |> Enum.filter(&User.confirmed?/1)

  # ---- export ----

  @doc "All messages of a form as CSV, one column per question ever asked."
  def to_csv(%Form{} = form) do
    messages = list_messages(form)
    labels = messages |> Enum.flat_map(&labels/1) |> Enum.uniq()

    [["Received" | labels] | Enum.map(messages, &csv_row(&1, labels))]
    |> Enum.map_join("\r\n", &csv_line/1)
  end

  defp labels(message), do: Enum.map(message.answers, & &1["label"])

  defp csv_row(message, labels) do
    values = Map.new(message.answers, &{&1["label"], &1["value"]})
    [DateTime.to_iso8601(message.inserted_at) | Enum.map(labels, &Map.get(values, &1, ""))]
  end

  defp csv_line(cells), do: Enum.map_join(cells, ",", &csv_cell/1)

  defp csv_cell(value),
    do: ~s(") <> (value |> defuse() |> String.replace(~s("), ~s(""))) <> ~s(")

  # A spreadsheet would run a visitor's "=…" as a formula. Phone numbers are fine.
  defp defuse(value) do
    if value =~ ~r/^[=+\-@\t\r]/ and not (value =~ ~r/^[+\-]?[\d\s().\-]+$/),
      do: "'" <> value,
      else: value
  end
end
