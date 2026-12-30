defmodule MastheadWeb.ModulesTest do
  use MastheadWeb.ConnCase

  import Ecto.Query
  import Phoenix.LiveViewTest

  alias Masthead.{Accounts, Content, Forms, Licenses, Modules, Products, Repo, Sites}
  alias Masthead.CLI.{Instructions, Tools}
  alias MastheadWeb.ModuleContent

  setup %{conn: conn} do
    Masthead.Themes.Seed.run()
    System.put_env("FEATURES", "modules")
    Application.put_env(:masthead, :payments, Masthead.Payments.Local)

    on_exit(fn ->
      System.delete_env("FEATURES")
      Application.put_env(:masthead, :payments, Masthead.Payments.Stub)
    end)

    user = new_user()
    slug = "mod#{System.unique_integer([:positive])}"
    {:ok, site} = Sites.create_site(%{"slug" => slug, "name" => "Bakery"}, user)
    %{conn: log_in(conn, user), site: site, user: user}
  end

  defp new_user do
    n = System.unique_integer([:positive])

    {:ok, user} =
      Accounts.register_user(%{"email" => "mod-#{n}@example.com", "password" => "password1234"})

    user |> Ecto.Changeset.change(confirmed_at: DateTime.utc_now(:second)) |> Repo.update!()
  end

  defp log_in(conn, user),
    do: conn |> Plug.Test.init_test_session(%{}) |> put_session(:user_id, user.id)

  defp on_site(site), do: %{build_conn() | host: "#{site.slug}.lvh.me"}
  defp visit(site, path), do: site |> on_site() |> get(path)

  defp with_forms(%{site: site}) do
    {:ok, _row} = Modules.add_free(site, "forms")
    {:ok, form} = Forms.create_form(site, contact())
    %{form: form}
  end

  defp contact do
    %{
      "name" => "Contact",
      "fields" => [
        %{"label" => "Name", "required" => true},
        %{"label" => "Email", "type" => "email", "required" => true},
        %{"label" => "Cake", "type" => "select", "options" => "Lemon\nApple <b>"},
        %{"label" => "News {{ site.name }}", "type" => "checkbox"}
      ]
    }
  end

  defp with_products(%{site: site}) do
    Modules.gift(site, "products", 12)

    {:ok, cake} =
      Products.create_product(site, %{
        "name" => "Lemon cake",
        "price" => "12,50",
        "category" => "Cakes",
        "description" => "With **zest**",
        "published" => true
      })

    {:ok, _} =
      Products.create_product(site, %{"name" => "Rye", "category" => "Bread", "published" => true})

    {:ok, _} = Products.create_product(site, %{"name" => "Secret"})
    %{cake: cake}
  end

  defp page(site, attrs) do
    base = %{"title" => "About", "slug" => "about", "published" => true}
    {:ok, page} = Content.create_page(site.id, Map.merge(base, attrs))
    page
  end

  defp token(form, age \\ 10) do
    shown = System.system_time(:second) - age
    Phoenix.Token.sign(MastheadWeb.Endpoint, "module-form", {form.id, shown})
  end

  defp answers(form),
    do: %{"f0" => "Ann", "f1" => "ann@example.com", "f2" => "Lemon", "token" => token(form)}

  defp send_form(site, form, params), do: site |> on_site() |> post("/forms/#{form.slug}", params)

  # ---- the flag ----

  describe "with the feature off" do
    setup context do
      Map.merge(with_forms(context), with_products(context))
    end

    test "nothing of it shows", %{conn: conn, site: site} do
      page(site, %{"body" => "Hi [form:contact]"})
      System.delete_env("FEATURES")

      {:ok, _view, html} = live(conn, ~p"/#{site.slug}")
      refute html =~ "Modules"

      for path <- ~w(modules forms products forms/new products/new) do
        assert {:error, {:redirect, %{to: to}}} = live(conn, "/#{site.slug}/#{path}")
        assert to == "/#{site.slug}"
      end

      assert visit(site, "/products").status == 404
      assert visit(site, "/products/lemon-cake").status == 404
      assert visit(site, "/forms/contact").status == 404
      assert html_response(visit(site, "/about"), 200) =~ "[form:contact]"
      refute Enum.any?(Tools.definitions(), &(&1.name == "list_modules"))
    end
  end

  # ---- catalogue ----

  test "a free module is added with one click and appears in the sidebar", %{
    conn: conn,
    site: site
  } do
    {:ok, view, html} = live(conn, ~p"/#{site.slug}/modules")
    assert html =~ "€10 a month"
    assert html =~ "Coming soon"
    refute has_element?(view, "#module-ecommerce button")

    view |> element("#module-forms button", "Add Forms") |> render_click()
    assert_redirect(view, "/#{site.slug}/forms")

    {:ok, view, _html} = live(conn, ~p"/#{site.slug}")
    assert has_element?(view, ".module-nav a[href='/#{site.slug}/forms']", "Forms")

    {:ok, view, _html} = live(conn, ~p"/#{site.slug}/modules")
    view |> element("#module-forms button", "Turn off") |> render_click()
    refute Modules.on?(site, "forms")
  end

  test "the pages to manage a site share a dropdown, open on those pages", %{
    conn: conn,
    site: site
  } do
    {:ok, view, _html} = live(conn, ~p"/#{site.slug}/posts")
    refute has_element?(view, "#nav-manage[open]")

    for name <- ~w(Theme Users Modules Settings),
        do: assert(has_element?(view, "#nav-manage a", name))

    {:ok, view, _html} = live(conn, ~p"/#{site.slug}/users")
    assert has_element?(view, "#nav-manage[open] a.active", "Users")
  end

  test "a paid module is bought at the checkout", %{conn: conn, site: site} do
    {:ok, view, _html} = live(conn, ~p"/#{site.slug}/modules")
    view |> element("#module-products button", "Add Products") |> render_click()
    view |> element("#buy-module .plan-card", "yearly") |> render_click()
    {path, _flash} = assert_redirect(view)
    assert path =~ "/dev/checkout?"
    assert path =~ "amount=5000"
    refute Modules.on?(site, "products")
  end

  test "a page of a module the site hasn't got leads to the catalogue", %{conn: conn, site: site} do
    assert {:error, {:redirect, %{to: to}}} = live(conn, ~p"/#{site.slug}/products")
    assert to == "/#{site.slug}/modules"
  end

  test "a stranger gets nowhere", %{site: site} = context do
    %{form: form} = with_forms(context)
    stranger = log_in(build_conn(), new_user())
    assert {:error, {:redirect, %{to: "/sites"}}} = live(stranger, ~p"/#{site.slug}/modules")
    assert_error_sent 404, fn -> get(stranger, "/#{site.slug}/forms/#{form.id}/messages.csv") end
  end

  # ---- forms ----

  describe "forms" do
    setup :with_forms

    test "are made and changed in the admin", %{conn: conn, site: site} do
      {:ok, view, html} = live(conn, ~p"/#{site.slug}/forms/new")
      assert html =~ "Message"
      render_click(view, "add_field")
      render_click(view, "move_field", %{"index" => "3", "by" => "-3"})
      render_click(view, "remove_field", %{"index" => "1"})

      view
      |> form("#form-editor",
        form: %{name: "Order", fields: %{"0" => %{label: "What", type: "textarea"}}}
      )
      |> render_submit()

      assert %{fields: fields} = Forms.get_form_by_slug(site.id, "order")

      assert Enum.map(fields, &{&1.label, &1.type}) ==
               [{"What", "textarea"}, {"Email", "email"}, {"Message", "textarea"}]
    end

    test "show their messages when their row is clicked", %{conn: conn, site: site, form: form} do
      {:ok, view, _html} = live(conn, ~p"/#{site.slug}/forms")
      view |> element("#form-#{form.id} a.row-title") |> render_click()
      assert_redirect(view, "/#{site.slug}/forms/#{form.id}/messages")
    end

    test "say what is wrong", %{conn: conn, site: site} do
      {:ok, view, _html} = live(conn, ~p"/#{site.slug}/forms/new")
      html = view |> form("#form-editor", form: %{name: ""}) |> render_submit()
      assert html =~ "can&#39;t be blank"
      # The name Contact is taken by the form that is there already.
      html = view |> form("#form-editor", form: %{name: "Contact"}) |> render_submit()
      assert html =~ "another form has this address"
    end

    test "show up in pages, Markdown and Liquid, and can't inject either", %{site: site} do
      page(site, %{"body" => "# Hi\n\n[form:contact]\n\nMail [form:nope] us"})
      html = html_response(visit(site, "/about"), 200)
      assert html =~ ~s(action="/forms/contact")
      assert html =~ "Apple &lt;b&gt;"
      refute html =~ "[form:"

      page(site, %{
        "slug" => "liquid",
        "format" => "html",
        "body" => "<div>{{ site.name }} [form:contact]</div>"
      })

      html = html_response(visit(site, "/liquid"), 200)
      assert html =~ "<div>Bakery"
      assert html =~ ~s(action="/forms/contact")
      assert html =~ "News &#123;{ site.name }}"
    end

    test "disappear from pages when the module is off", %{site: site} do
      page(site, %{"body" => "Hi [form:contact]"})
      Modules.remove_free(site, "forms")
      html = html_response(visit(site, "/about"), 200)
      refute html =~ "form:contact"
      refute html =~ "<form class=\"mh"
      assert visit(site, "/forms/contact").status == 404
    end

    test "take a message in and mail it", %{site: site, form: form, conn: conn, user: user} do
      params = Map.merge(answers(form), %{"f0" => "Ann <script>", "about" => "Lemon cake"})
      sent = send_form(site, form, params)
      assert redirected_to(sent) == "/forms/contact?sent=1"
      assert html_response(visit(site, "/forms/contact?sent=1"), 200) =~ "Thank you"

      assert [%{answers: answers, read_at: nil}] = Forms.list_messages(form)

      assert answers == [
               %{"label" => "About", "value" => "Lemon cake"},
               %{"label" => "Name", "value" => "Ann <script>"},
               %{"label" => "Email", "value" => "ann@example.com"},
               %{"label" => "Cake", "value" => "Lemon"},
               %{"label" => "News {{ site.name }}", "value" => "No"}
             ]

      mails = Repo.all(from j in Oban.Job, where: j.args["to"] == ^user.email, select: j.args)
      mail = Enum.find(mails, &(&1["subject"] =~ "new message"))
      assert mail["html_body"] =~ "Ann &lt;script&gt;"

      {:ok, view, html} = live(conn, ~p"/#{site.slug}/forms/#{form.id}/messages")
      assert html =~ "Ann &lt;script&gt;"
      # Seeing it in the list doesn't count as reading it.
      assert [%{read_at: nil, id: id}] = Forms.list_messages(form)
      view |> element("#message-#{id} a.row-title") |> render_click()
      assert_redirect(view, "/#{site.slug}/forms/#{form.id}/messages/#{id}")
    end

    test "open each message on its own page", %{conn: conn, site: site, form: form} do
      [first, second, third] =
        for name <- ~w(Ann Bob Cas) do
          {:ok, message} = Forms.submit(site, form, Map.put(answers(form), "f0", name))
          message
        end

      path = "/#{site.slug}/forms/#{form.id}/messages"
      {:ok, view, html} = live(conn, "#{path}/#{second.id}")
      assert html =~ "Bob"
      assert has_element?(view, ~s(a[href="mailto:ann@example.com?subject=Re%3A%20Contact"]))
      assert has_element?(view, ~s(a[href="#{path}/#{first.id}"]), "Older")
      assert has_element?(view, ~s(a[href="#{path}/#{third.id}"]), "Newer")
      assert has_element?(view, ~s(.breadcrumbs a[href="/#{site.slug}/forms"]), "Forms")
      assert has_element?(view, ~s(.breadcrumbs a[href="#{path}"]), form.name)

      read = for %{read_at: %DateTime{}, id: id} <- Forms.list_messages(form), do: id
      assert read == [second.id]

      view |> element("button", "Delete") |> render_click()
      assert_redirect(view, path)
      assert Enum.map(Forms.list_messages(form), & &1.id) == [third.id, first.id]
    end

    test "are inserted from the page and post editor", %{conn: conn, site: site} do
      page = page(site, %{"body" => "Hi"})

      {:ok, post} =
        Content.create_post(site.id, %{"title" => "News", "slug" => "news", "body" => "Hi"})

      for {path, entity} <- [{"pages/#{page.id}", "page"}, {"posts/#{post.id}", "post"}] do
        {:ok, view, _html} = live(conn, "/#{site.slug}/#{path}/edit")
        view |> element("##{entity}-form-picker button", "Insert form") |> render_click()
        view |> element("##{entity}-form-picker button", "Contact") |> render_click()

        editor = "#{entity}-body-editor-markdown"
        assert has_element?(view, "##{editor}")

        assert_push_event(view, "editor_insert", %{
          id: ^editor,
          text: "[form:contact]",
          block: true
        })

        refute has_element?(view, "##{entity}-form-picker .dialog")
      end

      Modules.remove_free(site, "forms")
      {:ok, view, _html} = live(conn, "/#{site.slug}/pages/#{page.id}/edit")
      assert has_element?(view, "button", "Insert image")
      refute has_element?(view, "button", "Insert form")
    end

    test "don't open a message of another form", %{conn: conn, site: site, form: form} do
      {:ok, other} = Forms.create_form(site, Map.put(contact(), "name", "Other"))
      {:ok, message} = Forms.submit(site, form, answers(form))

      assert_raise Ecto.NoResultsError, fn ->
        live(conn, "/#{site.slug}/forms/#{other.id}/messages/#{message.id}")
      end
    end

    test "can't put more than an address in the reply link", %{conn: conn, site: site, form: form} do
      input = Map.put(answers(form), "f1", "a?cc=b@example.com")
      {:ok, message} = Forms.submit(site, form, input)
      {:ok, _view, html} = live(conn, "/#{site.slug}/forms/#{form.id}/messages/#{message.id}")
      assert html =~ "mailto:a%3Fcc%3Db@example.com?subject"
    end

    test "keep what was typed when something is missing", %{site: site, form: form} do
      params = Map.merge(answers(form), %{"f1" => "nonsense", "f2" => "Pear"})
      html = html_response(send_form(site, form, params), 422)
      assert html =~ "look like an email address"
      assert html =~ "choose one of the options"
      assert html =~ ~s(value="Ann")
      assert Forms.list_messages(form) == []
    end

    test "turn bots away", %{site: site, form: form} do
      bot = Map.put(answers(form), "website", "https://spam")
      assert redirected_to(send_form(site, form, bot)) =~ "sent=1"
      too_fast = Map.put(answers(form), "token", token(form, 0))
      assert send_form(site, form, too_fast).status == 422
      assert send_form(site, form, Map.delete(answers(form), "token")).status == 422
      assert send_form(site, form, Map.put(answers(form), "token", ["x"])).status == 422
      assert Forms.list_messages(form) == []
    end

    test "take five messages from one visitor in ten minutes", %{site: site, form: form} do
      for _ <- 1..5, do: assert(send_form(site, form, answers(form)).status == 302)
      assert html_response(send_form(site, form, answers(form)), 422) =~ "several messages"
    end

    test "stop at the free limit, which deleting messages doesn't lift", %{site: site, form: form} do
      input = answers(form)
      for _ <- 1..50, do: assert({:ok, _} = Forms.submit(site, form, input))
      Forms.delete_messages(form)
      assert Forms.submit(site, form, input) == {:error, :full}
      assert html_response(send_form(site, form, input), 422) =~ "take messages right now"

      {:ok, site} = Licenses.grant(site)
      assert {:ok, _} = Forms.submit(site, form, input)
    end

    test "keep their messages readable when the module is off", %{
      conn: conn,
      site: site,
      form: form
    } do
      {:ok, _} = Forms.submit(site, form, answers(form))
      Modules.remove_free(site, "forms")
      {:ok, _view, html} = live(conn, ~p"/#{site.slug}/forms")
      assert html =~ "Forms is off"
      {:ok, _view, html} = live(conn, ~p"/#{site.slug}/forms/#{form.id}/messages")
      assert html =~ "ann@example.com"
    end

    test "export to a CSV no spreadsheet will run", %{conn: conn, site: site, form: form} do
      {:ok, _} = Forms.submit(site, form, Map.put(answers(form), "f0", ~s(=1+"2")))
      csv = response(get(conn, "/#{site.slug}/forms/#{form.id}/messages.csv"), 200)
      assert csv =~ ~s("'=1+""2""")
    end
  end

  # ---- products ----

  describe "products" do
    setup :with_products

    test "have a page, a list and a place in the menu", %{site: site} do
      html = html_response(visit(site, "/products"), 200)
      assert html =~ "Lemon cake"
      assert html =~ "€12.50"
      refute html =~ "Secret"
      assert html =~ ~r/href="\/products"[^>]*>\s*Products/

      html = html_response(visit(site, "/products?category=Bread"), 200)
      refute html =~ "Lemon cake"

      html = html_response(visit(site, "/products/lemon-cake"), 200)
      assert html =~ "<strong>zest</strong>"
      assert length(Regex.scan(~r/<h1/, html)) == 1
      assert visit(site, "/products/secret").status == 404
      assert response(visit(site, "/sitemap.xml"), 200) =~ "/products/lemon-cake"
    end

    test "can be put on a page, per category", %{site: site} do
      page(site, %{"body" => "[products:cakes]"})
      html = html_response(visit(site, "/about"), 200)
      assert html =~ "Lemon cake"
      refute html =~ "Rye"
    end

    test "leave a page the owner has at /products alone", %{site: site} do
      page(site, %{"slug" => "products", "title" => "Our things", "body" => "Mine"})
      html = html_response(visit(site, "/products"), 200)
      assert html =~ "Mine"
      refute html =~ "Lemon cake"
      assert visit(site, "/products/lemon-cake").status == 200
    end

    test "are ordered through a form", %{site: site} = context do
      with_forms(context)
      Products.update_settings(site, %{"order_form" => "contact"})
      html = html_response(visit(site, "/products/lemon-cake"), 200)
      assert html =~ "/forms/contact?about=Lemon+cake"

      assert html_response(visit(site, "/forms/contact?about=Lemon+cake"), 200) =~
               "<strong>Lemon cake</strong>"
    end

    test "are made and changed in the admin", %{conn: conn, site: site, cake: cake} do
      {:ok, view, _html} = live(conn, ~p"/#{site.slug}/products/#{cake.id}/edit")

      assert view |> form("#product-editor", product: %{price: "a lot"}) |> render_submit() =~
               "12.50"

      view
      |> form("#product-editor", product: %{price: "", available: "false"})
      |> render_submit()

      assert %{price_cents: nil, available: false} = Products.get_product!(site.id, cake.id)

      {:ok, view, _html} = live(conn, ~p"/#{site.slug}/products")

      view
      |> form("#catalogue-settings", settings: %{title: "Shop", currency: "GBP"})
      |> render_submit()

      assert %{"title" => "Shop", "currency" => "GBP"} = Products.settings(site)
      view |> element("#product-#{cake.id} button", "Delete") |> render_click()
      refute Products.get_product_by_slug(site.id, "lemon-cake")
    end

    test "open from their row", %{conn: conn, site: site, cake: cake} do
      {:ok, view, _html} = live(conn, ~p"/#{site.slug}/products")
      view |> element("#product-#{cake.id} a.row-title") |> render_click()
      assert_redirect(view, "/#{site.slug}/products/#{cake.id}/edit")
    end

    test "of another site stay out of reach", %{conn: conn, cake: cake, user: user} do
      {:ok, other} = Sites.create_site(%{"slug" => "other#{cake.id}", "name" => "Other"}, user)
      Modules.gift(other, "products", 12)

      assert_raise Ecto.NoResultsError, fn ->
        live(conn, ~p"/#{other.slug}/products/#{cake.id}/edit")
      end
    end
  end

  test "a page without embeds is left as it is", %{site: site} do
    for body <- ["plain", "[products", "a [form] b", "[form:]"] do
      assert ModuleContent.embed(body, site, :html) == body
    end
  end

  # ---- the CLI ----

  test "an agent builds forms and products, once a person added them", %{site: site, user: user} do
    call = &Tools.call(site, user, &1, &2)
    assert {:error, message} = call.("create_form", contact())
    assert message =~ "under Modules"

    Modules.add_free(site, "forms")
    Modules.gift(site, "products", 12)

    assert {:ok, %{embed: "[form:contact]"}} = call.("create_form", contact())

    fields = [%{"label" => "Fine"}, %{"type" => "colour"}]
    assert {:error, message} = call.("update_form", %{"form" => "contact", "fields" => fields})
    assert message =~ "fields 2: label: can't be blank"
    assert message =~ "fields 2: type: is invalid"

    empty = %{"name" => "Empty", "fields" => []}
    assert {:error, "fields: add at least one field"} = call.("create_form", empty)
    assert {:error, "title: " <> _} = call.("update_catalogue", %{"title" => %{"a" => 1}})

    assert {:ok, %{intro: "Hello"}} =
             call.("update_form", %{"form" => "contact", "intro" => "Hello"})

    assert {:ok, %{price: "3.00"}} = call.("create_product", %{"name" => "Bun", "price" => "3"})
    assert {:ok, %{price: nil}} = call.("update_product", %{"product" => "bun", "price" => nil})

    assert {:error, "image_ids" <> _} =
             call.("update_product", %{"product" => "bun", "image_ids" => [1]})

    assert {:error, "product: there is no" <> _} = call.("delete_product", %{"product" => "nope"})
    assert {:ok, %{deleted: "bun"}} = call.("delete_product", %{"product" => "bun"})
    assert {:error, "order_form: " <> _} = call.("update_catalogue", %{"order_form" => "nope"})
    assert {:error, "currency: " <> _} = call.("update_catalogue", %{"currency" => "XXX"})
    changes = %{"order_form" => "contact", "title" => "Menu"}
    assert {:ok, %{"title" => "Menu", "currency" => "EUR"}} = call.("update_catalogue", changes)

    form = Forms.get_form_by_slug(site.id, "contact")
    {:ok, _message} = Forms.submit(site, form, answers(form))
    assert {:error, message} = call.("delete_form", %{"form" => "contact"})
    assert message =~ "has 1 messages"
    Forms.delete_messages(form)
    assert {:ok, %{deleted: "contact"}} = call.("delete_form", %{"form" => "contact"})

    assert {:ok, modules} = call.("list_modules", %{})
    assert for(%{on: true, module: key} <- modules, do: key) == ["forms", "products"]
    assert Instructions.text(site, user) =~ "## Modules"
  end
end
