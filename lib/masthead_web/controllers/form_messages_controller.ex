defmodule MastheadWeb.FormMessagesController do
  @moduledoc "A form's messages as a CSV file, for the site's members."
  use MastheadWeb, :controller

  alias Masthead.{Forms, Sites}

  def csv(conn, %{"site_slug" => slug, "id" => id}) do
    site = Sites.get_site_for_user_by_slug!(conn.assigns.current_user, slug)
    form = Forms.get_form!(site.id, id)

    # The mark at the start makes Excel read it as UTF-8.
    send_download(conn, {:binary, "\uFEFF" <> Forms.to_csv(form)},
      filename: "#{form.slug}-messages.csv",
      content_type: "text/csv"
    )
  end
end
