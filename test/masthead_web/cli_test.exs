defmodule MastheadWeb.CliTest do
  use MastheadWeb.ConnCase

  import Ecto.Query
  import Phoenix.LiveViewTest

  alias Masthead.{Accounts, Content, Repo, Sites, Themes}
  alias Masthead.Accounts.UserToken

  @verifier String.duplicate("v", 43)
  @challenge Base.url_encode64(:crypto.hash(:sha256, @verifier), padding: false)
  @state String.duplicate("s", 32)

  setup do
    Themes.Seed.run()
    user = new_user()
    slug = "cli#{System.unique_integer([:positive])}"
    {:ok, site} = Sites.create_site(%{"slug" => slug, "name" => "Bakery"}, user)
    %{user: user, site: site, token: log_in_cli(user)}
  end

  defp new_user do
    {:ok, user} =
      Accounts.register_user(%{
        "email" => "cli-#{System.unique_integer([:positive])}@example.com",
        "password" => "password1234"
      })

    user
  end

  defp log_in_cli(user, device \\ "laptop") do
    code = Accounts.create_cli_code(user, @challenge)
    {:ok, token, _user} = Accounts.log_in_cli(code, @verifier, device)
    token
  end

  defp api(token),
    do: build_conn() |> put_req_header("authorization", "Bearer " <> token)

  defp browser(user),
    do: build_conn() |> Plug.Test.init_test_session(%{}) |> put_session(:user_id, user.id)

  defp call(%{token: token, site: site}, tool, input \\ %{}) do
    token
    |> api()
    |> put_req_header("content-type", "application/json")
    |> post("/api/cli/v1/sites/#{site.slug}/call", Jason.encode!(%{tool: tool, input: input}))
  end

  defp ok(context, tool, input \\ %{}),
    do: json_response(call(context, tool, input), 200)["result"]

  defp refused(context, tool, input),
    do: json_response(call(context, tool, input), 422)["error"]

  defp visit(site, path) do
    build_conn() |> Map.put(:host, "#{site.slug}.lvh.me") |> get(path)
  end

  defp tmp_file(name, content) do
    path = Path.join(System.tmp_dir!(), "cli-#{System.unique_integer([:positive])}-#{name}")
    File.write!(path, content)
    on_exit(fn -> File.rm(path) end)
    %Plug.Upload{path: path, filename: name, content_type: "image/png"}
  end

  defp theme_zip(slug, version, overrides \\ %{}) do
    files =
      Map.merge(
        %{
          "manifest.json" =>
            Jason.encode!(%{
              name: "Mine",
              slug: slug,
              version: version,
              render_version: "v1",
              tokens: [
                %{key: "accent", label: "Accent", type: "color", default: "#111111"},
                %{key: "logo", label: "Logo", type: "file", default: ""}
              ]
            }),
          "theme.css" => "body{}",
          "templates/layout.liquid" => "<style>{{ theme.css }}</style>{{ content }}",
          "templates/index.liquid" => "index",
          "templates/post.liquid" => "{{ body_html }}",
          "templates/page.liquid" => "{{ body_html }}",
          "templates/not_found.liquid" => "missing",
          "templates/pages/home.liquid" =>
            "<h1>{{ page.page_options.heading }}</h1><img src=\"{{ theme.tokens.logo }}\">",
          "templates/pages/home.json" =>
            Jason.encode!(%{
              label: "Home",
              page_options: [%{key: "heading", label: "Heading", type: "string", default: "Hi"}]
            })
        },
        overrides
      )

    {:ok, {_, zip}} =
      :zip.create(~c"t.zip", for({n, b} <- files, do: {String.to_charlist(n), b}), [:memory])

    tmp_file("theme.zip", zip)
  end

  describe "logging in" do
    defp authorize_params(extra \\ %{}) do
      Map.merge(
        %{port: "50123", state: @state, code_challenge: @challenge, device: "<b>mac</b>"},
        extra
      )
    end

    test "goes through the browser: ask, allow, trade the code once", %{user: user} do
      page =
        browser(user) |> get(~p"/cli/authorize?#{authorize_params()}") |> html_response(200)

      assert page =~ user.email
      assert page =~ "&lt;b&gt;mac&lt;/b&gt;"

      conn = post(browser(user), ~p"/cli/authorize", authorize_params(%{decision: "allow"}))
      location = redirected_to(conn)
      assert String.starts_with?(location, "http://127.0.0.1:50123/callback?")
      %{"code" => code, "state" => @state} = URI.decode_query(URI.parse(location).query)

      body = %{code: code, verifier: @verifier, device: "mac"}
      answer = build_conn() |> post("/api/cli/v1/login", body) |> json_response(200)
      assert %{"token" => "mhc_" <> _ = token, "email" => email} = answer
      assert email == user.email

      assert %{"email" => ^email} = token |> api() |> get("/api/cli/v1/me") |> json_response(200)
      assert build_conn() |> post("/api/cli/v1/login", body) |> json_response(400)
    end

    test "nothing is granted by visiting, cancelling, or signed out", %{user: user} do
      codes = fn -> Repo.aggregate(where(UserToken, context: "cli_code"), :count) end

      get(browser(user), ~p"/cli/authorize?#{authorize_params()}")
      conn = post(browser(user), ~p"/cli/authorize", authorize_params(%{decision: "deny"}))
      assert redirected_to(conn) =~ "error=access_denied"

      conn = get(build_conn(), ~p"/cli/authorize?#{authorize_params()}")
      assert redirected_to(conn) == "/login"
      # Logging in brings the person back to the question, with all of it.
      assert get_session(conn, :user_return_to) =~ "code_challenge=#{@challenge}"

      assert codes.() == 0
    end

    test "only takes a port, a state and a challenge that look right", %{user: user} do
      for bad <- [
            %{port: "80@evil.example"},
            %{port: "0"},
            %{port: "70000"},
            %{state: "x"},
            %{state: @state <> "\r\n"},
            %{code_challenge: "short"}
          ] do
        params = authorize_params(Map.put(bad, :decision, "allow"))
        assert browser(user) |> get(~p"/cli/authorize?#{params}") |> html_response(400)
        assert browser(user) |> post(~p"/cli/authorize", params) |> html_response(400)
      end
    end

    test "a code needs its verifier, burns on a wrong one, and runs out", %{user: user} do
      code = Accounts.create_cli_code(user, @challenge)
      assert :error = Accounts.log_in_cli(code, "wrong", "x")
      assert :error = Accounts.log_in_cli(code, @verifier, "x")

      code = Accounts.create_cli_code(user, @challenge)
      old = DateTime.add(DateTime.utc_now(:second), -6, :minute)
      Repo.update_all(where(UserToken, context: "cli_code"), set: [inserted_at: old])
      assert :error = Accounts.log_in_cli(code, @verifier, "x")
    end
  end

  describe "a login" do
    test "is refused without a good token", %{token: token} do
      assert build_conn() |> get("/api/cli/v1/me") |> json_response(401)
      assert "mhc_nope" |> api() |> get("/api/cli/v1/me") |> json_response(401)
      assert (token <> "x") |> api() |> get("/api/cli/v1/me") |> json_response(401)
    end

    test "an email or code token is no CLI token", %{user: user} do
      reset = Accounts.generate_email_token(user, "reset_password")
      code = Accounts.create_cli_code(user, @challenge)
      for raw <- [reset, code], do: refute(Accounts.get_user_by_cli_token("mhc_" <> raw))
    end

    test "ends with logout, 90 idle days, a password reset, and a disabled account", %{user: user} do
      token = log_in_cli(user)
      assert token |> api() |> delete("/api/cli/v1/session") |> response(204)
      refute Accounts.get_user_by_cli_token(token)

      token = log_in_cli(user)
      old = DateTime.add(DateTime.utc_now(:second), -91, :day)
      Repo.update_all(where(UserToken, context: "cli"), set: [last_used_at: old])
      refute Accounts.get_user_by_cli_token(token)

      token = log_in_cli(user)
      {:ok, _} = Accounts.reset_user_password(user, %{"password" => "newpassword1"})
      refute Accounts.get_user_by_cli_token(token)

      token = log_in_cli(user)
      {:ok, _} = Accounts.disable_user(user)
      refute Accounts.get_user_by_cli_token(token)
    end

    test "moves its last use on", %{user: user, token: token} do
      old = DateTime.add(DateTime.utc_now(:second), -10, :day)
      Repo.update_all(where(UserToken, context: "cli"), set: [last_used_at: old])
      assert Accounts.get_user_by_cli_token(token)
      assert [login] = Accounts.list_cli_logins(user)
      assert DateTime.after?(login.last_used_at, old)
    end

    test "a suspended account is told to confirm its email", %{user: user, token: token} do
      user |> Ecto.Changeset.change(suspended_at: DateTime.utc_now(:second)) |> Repo.update!()
      conn = token |> api() |> get("/api/cli/v1/me")
      assert json_response(conn, 403)["error"] =~ "/verify"
    end

    test "the account page lists it and logs it out", %{user: user, token: token} do
      other = new_user()
      other_token = log_in_cli(other)
      [other_login] = Accounts.list_cli_logins(other)
      [login] = Accounts.list_cli_logins(user)

      {:ok, view, html} = live(browser(user), ~p"/account")
      assert html =~ "laptop"

      render_hook(view, "log_out_cli", %{"id" => to_string(other_login.id)})
      assert Accounts.get_user_by_cli_token(other_token)

      view |> element("#cli-login-#{login.id} button") |> render_click()
      refute has_element?(view, "#cli-login-#{login.id}")
      refute Accounts.get_user_by_cli_token(token)
    end
  end

  describe "sites" do
    test "lists yours, and makes one that is live", %{token: token, site: site} do
      slug = "new#{System.unique_integer([:positive])}"

      conn = token |> api() |> post("/api/cli/v1/sites", %{slug: slug, name: "New"})
      assert %{"slug" => ^slug, "online" => true} = json_response(conn, 201)

      sites = token |> api() |> get("/api/cli/v1/sites") |> json_response(200)
      assert Enum.sort(Enum.map(sites, & &1["slug"])) == Enum.sort([site.slug, slug])
      assert visit(%{slug: slug}, "/").status == 200

      conn = token |> api() |> post("/api/cli/v1/sites", %{slug: "admin", name: "New"})
      assert json_response(conn, 422)["error"] =~ "slug"
    end

    test "someone else's site doesn't exist, not even for a platform admin", %{site: site} do
      stranger = new_user()
      {:ok, admin} = Accounts.set_admin(new_user(), true)

      for user <- [stranger, admin], token = log_in_cli(user) do
        assert json_response(call(%{token: token, site: site}, "get_site"), 404)

        for {verb, path} <- [get: "instructions", post: "theme", post: "uploads"] do
          conn =
            dispatch(api(token), @endpoint, verb, "/api/cli/v1/sites/#{site.slug}/#{path}", %{})

          assert json_response(conn, 404)
        end
      end
    end

    test "instructions say how the site is now", %{token: token, site: site} do
      conn = token |> api() |> get("/api/cli/v1/sites/#{site.slug}/instructions")
      text = response(conn, 200)
      assert text =~ "Building Bakery with the Masthead CLI"
      assert text =~ "(`template`): blog"
      # The guide only names tools that exist.
      names = Enum.map(Masthead.CLI.Tools.definitions(), & &1.name)

      for name <- ~w(update_site get_theme set_theme_tokens create_page
                     create_post),
          do: assert(name in names and text =~ name)
    end
  end

  describe "tools" do
    test "every definition is a schema whose required inputs exist", %{token: token} do
      tools = token |> api() |> get("/api/cli/v1/tools") |> json_response(200)
      assert length(tools) > 20

      for %{"input_schema" => schema, "kind" => kind} = tool <- tools do
        assert kind in ~w(read write)

        assert Enum.all?(schema["required"], &Map.has_key?(schema["properties"], &1)),
               tool["name"]
      end
    end

    test "every tool answers, whatever junk it is given", context do
      junk = [
        nil,
        "",
        "x",
        0,
        -1,
        99_999_999_999_999_999_999,
        1.5,
        true,
        [],
        [1],
        %{},
        %{"a" => 1}
      ]

      for %{name: name, input_schema: %{properties: properties}} <-
            Masthead.CLI.Tools.definitions(),
          value <- junk do
        input = Map.new(properties, fn {key, _} -> {to_string(key), value} end)
        # Address and availability are kept: the next calls need the site.
        unless name in ~w(change_address set_online),
          do: assert(call(context, name, input).status in [200, 422], "#{name} #{inspect(value)}")
      end
    end

    test "says what is wrong with a call", context do
      assert refused(context, "make_coffee", %{}) =~ "no tool make_coffee"
      assert refused(context, "create_page", %{}) =~ "title is required"
      assert refused(context, "create_page", %{title: "A", publish: true}) =~ "publish isn't one"
      assert refused(context, "get_page", %{page: "nope"}) =~ "There is no page"
    end

    test "sets the site up, and moves it", %{site: site} = context do
      view = ok(context, "update_site", %{title: "Bread", description: "Fresh"})
      assert %{"title" => "Bread", "description" => "Fresh", "name" => "Bakery"} = view

      moved = "moved#{System.unique_integer([:positive])}"
      answer = json_response(call(context, "change_address", %{slug: moved}), 200)
      assert answer["site"] == moved
      assert json_response(call(context, "get_site"), 404)

      context = %{context | site: %{site | slug: moved}}
      assert %{"online" => false} = ok(context, "set_online", %{online: false})
      assert visit(context.site, "/").status == 404
      assert %{"online" => true} = ok(context, "set_online", %{online: true})
    end

    test "only the owner's own take-down is undone", %{site: site} = context do
      {:ok, _} = Sites.disable_site(site)
      assert refused(context, "set_online", %{online: true}) =~ "contact support"
    end

    test "makes, changes and deletes pages", %{site: site} = context do
      page = ok(context, "create_page", %{title: "About us", body: "# Hello"})
      assert %{"slug" => "about-us", "published" => false} = page
      assert visit(site, "/about-us").status == 404

      ok(context, "update_page", %{page: "about-us", published: true})
      assert visit(site, "/about-us").resp_body =~ "Hello"
      assert ok(context, "get_page", %{page: page["id"]})["body"] == "# Hello"

      assert %{"total" => 1, "pages" => [%{"slug" => "about-us"}]} = ok(context, "list_pages")
      ok(context, "delete_page", %{page: "about-us"})
      assert %{"total" => 0} = ok(context, "list_pages")
    end

    test "a homepage has to be published, and a refusal leaves nothing",
         %{site: site} = context do
      assert refused(context, "create_page", %{title: "Home", homepage: true}) =~ "draft"
      assert Content.list_pages(site.id) == []

      input = %{title: "Home", body: "Welcome in", published: true, homepage: true}
      assert %{"homepage" => true} = ok(context, "create_page", input)
      assert visit(site, "/").resp_body =~ "Welcome in"
      assert %{"homepage" => nil} = ok(context, "update_site", %{homepage: nil})
    end

    test "a theme page takes the theme's templates and options", context do
      assert refused(context, "create_page", %{title: "B", template: "nope"}) =~ "one of blog"

      page =
        ok(context, "create_page", %{
          title: "News",
          template: "blog",
          page_options: %{layout: "wide", show_navigation: false}
        })

      assert %{"format" => "theme", "template" => "blog"} = page
      assert page["page_options"] == %{"layout" => "wide", "show_navigation" => "false"}

      page = ok(context, "update_page", %{page: "news", page_options: %{layout: nil}})
      assert page["page_options"] == %{"show_navigation" => "false"}

      assert refused(context, "update_page", %{page: "news", page_options: %{layout: "huge"}}) =~
               "page_options: layout: must be one of contained, wide"
    end

    test "makes posts, by their author, with new and known tags", %{user: user} = context do
      ok(context, "create_tag", %{name: "Case Studies"})

      post =
        ok(context, "create_post", %{
          title: "Rye",
          published: true,
          tags: ["case-studies", "Bread", "bread"],
          excerpt: "Dark"
        })

      assert Enum.sort(post["tags"]) == ["Bread", "Case Studies"]
      assert Content.fetch_post(context.site.id, "rye").author_id == user.id
      assert Repo.reload(user).activated_at

      post = ok(context, "update_post", %{post: "rye", title: "Rye bread"})
      assert length(post["tags"]) == 2
      assert %{"total" => 1} = ok(context, "list_posts", %{tag: "bread"})
      assert %{"total" => 0} = ok(context, "list_posts", %{status: "draft"})

      ok(context, "delete_tag", %{tag: "Bread"})
      assert ok(context, "get_post", %{post: "rye"})["tags"] == ["Case Studies"]
      assert refused(context, "create_page", %{title: "X", filter_tags: ["nope"]}) =~ "no tag"
    end

    test "sets theme tokens, and refuses ones that aren't there", %{site: site} = context do
      answer = ok(context, "set_theme_tokens", %{tokens: %{accent: "#ff0000", show_search: true}})
      assert answer["token_values"] == %{"accent" => "#ff0000", "show_search" => "true"}
      assert visit(site, "/").resp_body =~ "--accent: #ff0000"
      assert refused(context, "set_theme_tokens", %{tokens: %{color: "red"}}) =~ "no such field"

      theme = ok(context, "get_theme")
      assert theme["token_values"]["accent"] == "#ff0000"
      assert Enum.any?(theme["theme_pages"], &(&1["template"] == "blog"))
    end

    test "someone's private theme can't be seen or used", context do
      {:ok, theme} = Themes.Package.install(theme_zip("secret", "1.0.0").path, new_user().id)
      assert refused(context, "get_theme", %{theme: theme.id}) =~ "There is no theme"
      assert refused(context, "use_theme", %{theme: theme.id}) =~ "There is no theme"

      {:ok, _} = Themes.publish_theme(theme)
      assert %{"in_use" => true} = ok(context, "use_theme", %{theme: theme.id})
    end

    test "a domain needs a license", %{site: site} = context do
      assert refused(context, "set_domain", %{domain: "bakery.example"}) =~ "license"
      {:ok, _} = Masthead.Licenses.grant(site)
      answer = ok(context, "set_domain", %{domain: "bakery.example"})
      assert %{"status" => "pending_dns", "dns_records" => %{"txt" => _}} = answer
      assert %{"domain" => nil} = ok(context, "remove_domain")
    end
  end

  describe "files" do
    defp push_theme(%{token: token, site: site}, zip, params \\ %{}) do
      token
      |> api()
      |> post("/api/cli/v1/sites/#{site.slug}/theme", Map.put(params, :theme, zip))
    end

    defp upload(%{token: token, site: site}, file),
      do: token |> api() |> post("/api/cli/v1/sites/#{site.slug}/uploads", %{file: file})

    test "a whole site: a theme, an image in it, a homepage", %{site: site} = context do
      ok(context, "set_theme_tokens", %{tokens: %{accent: "#ff0000", show_search: true}})

      theme = json_response(push_theme(context, theme_zip("mine", "1.0.0")), 200)["result"]
      assert %{"in_use" => true, "version" => "1.0.0"} = theme
      # accent is known to the new theme, show_search isn't.
      assert Repo.reload(site).theme_tokens == %{"accent" => "#ff0000"}

      file = json_response(upload(context, tmp_file("logo.png", "png")), 201)["result"]
      ok(context, "set_theme_tokens", %{tokens: %{logo: file["id"]}})

      ok(context, "create_page", %{
        title: "Home",
        template: "home",
        published: true,
        homepage: true,
        page_options: %{heading: "Fresh bread"}
      })

      html = visit(site, "/").resp_body
      assert html =~ "<h1>Fresh bread</h1>"
      assert html =~ ~s(<img src="#{file["url"]}">)

      # Same version: no. A newer one: in place, and shown at once.
      assert json_response(push_theme(context, theme_zip("mine", "1.0.0")), 422)["error"] =~
               "not newer"

      changed = %{"templates/pages/home.liquid" => "<h2>{{ page.page_options.heading }}</h2>"}

      again =
        json_response(push_theme(context, theme_zip("mine", "1.0.1", changed)), 200)["result"]

      assert again["id"] == theme["id"]
      assert visit(site, "/").resp_body =~ "<h2>Fresh bread</h2>"

      assert ok(context, "use_theme", %{theme: Themes.get_built_in_by_slug("default").id})[
               "pages_without_template"
             ] == ["home"]
    end

    defp pull(%{token: token, site: site}, params \\ %{}),
      do: token |> api() |> get("/api/cli/v1/sites/#{site.slug}/theme", params)

    test "a theme comes back whole, and can be pushed again", context do
      extra = %{"assets/fonts/a.woff2" => <<0, 255>>, "assets/app.js" => "1"}
      zip = theme_zip("mine", "1.0.0", extra)
      assert push_theme(context, zip).status == 200

      conn = pull(context)
      assert response_content_type(conn, :zip) =~ "application/zip"
      {:ok, sent} = :zip.unzip(File.read!(zip.path), [:memory])
      {:ok, got} = :zip.unzip(response(conn, 200), [:memory])
      assert Enum.sort(got) == Enum.sort(sent)

      # By name too, when the site is on another.
      ok(context, "use_theme", %{theme: "default"})
      assert pull(context, %{theme: "mine"}).status == 200
      assert json_response(pull(context), 422)["error"] =~ "masthead new"
    end

    test "only the author gets a theme's source", %{site: site} = context do
      {:ok, theme} = Themes.Package.install(theme_zip("theirs", "1.0.0").path, new_user().id)
      assert json_response(pull(context, %{theme: theme.id}), 422)["error"] =~ "There is no theme"

      {:ok, _} = Themes.publish_theme(theme)
      assert %{"in_use" => true} = ok(context, "use_theme", %{theme: "theirs"})
      assert Repo.reload(site).theme_id == theme.id
      assert json_response(pull(context), 422)["error"] =~ "someone else's"
    end

    test "a name means yours first, and never guesses between others'", context do
      name = "dup#{System.unique_integer([:positive])}"

      [a, b] =
        for _ <- 1..2 do
          {:ok, theme} = Themes.Package.install(theme_zip(name, "1.0.0").path, new_user().id)
          {:ok, theme} = Themes.publish_theme(theme)
          theme
        end

      error = refused(context, "use_theme", %{theme: name})
      assert error =~ "#{a.id} (" and error =~ "#{b.id} ("

      assert ok(context, "use_theme", %{theme: to_string(b.id)})["id"] == b.id
      # Now it is the site's.
      assert ok(context, "get_theme", %{theme: name})["id"] == b.id

      {:ok, mine} = Themes.Package.install(theme_zip(name, "1.0.0").path, context.user.id)
      assert ok(context, "get_theme", %{theme: name})["id"] == mine.id
      assert ok(context, "get_theme", %{theme: "MINE"})["id"] == mine.id
    end

    test "your themes say which sites they're on, without naming others'", context do
      {:ok, theme} = Themes.Package.install(theme_zip("mine", "1.0.0").path, context.user.id)
      stranger = new_user()

      for {user, prefix} <- [{context.user, "a"}, {stranger, "z"}] do
        slug = "#{prefix}#{System.unique_integer([:positive])}"
        {:ok, site} = Sites.create_site(%{"slug" => slug, "name" => "S"}, user)
        {:ok, _} = Sites.update_settings(site, %{"theme_id" => theme.id})
      end

      assert [%{"used_by" => %{"sites" => ["a" <> _], "others" => 1}, "public" => false}] =
               ok(context, "list_themes", %{from: "mine"})
    end

    test "activate=false only installs", %{site: site} = context do
      conn = push_theme(context, theme_zip("later", "1.0.0"), %{activate: "false"})
      assert %{"in_use" => false} = json_response(conn, 200)["result"]
      assert Repo.reload(site).theme_id == site.theme_id
      assert Enum.any?(ok(context, "list_themes"), &(&1["slug"] == "later"))
    end

    test "says what is wrong with a theme", context do
      bad = %{"templates/pages/home.json" => ~s({"page_options": [{"key": "A"}]})}

      assert json_response(push_theme(context, theme_zip("bad", "1.0.0", bad)), 422)["error"] =~
               "templates/pages/home.json"

      zip = tmp_file("theme.zip", "not a zip")
      assert json_response(push_theme(context, zip), 422)["error"] =~ "valid zip"

      assert json_response(push_theme(context, theme_zip("bad", "../../x")), 422)["error"] =~
               "version"
    end

    test "the extension decides, not the type the caller claims", context do
      error = json_response(upload(context, tmp_file("page.html", "<script>")), 422)["error"]
      assert error =~ "page.html: a site can store"
      file = json_response(upload(context, tmp_file("doc.pdf", "%PDF")), 201)["result"]
      assert file["content_type"] == "application/pdf"
    end

    test "deletes only the site's own", %{user: user} = context do
      {:ok, other} =
        Sites.create_site(
          %{"slug" => "o#{System.unique_integer([:positive])}", "name" => "O"},
          user
        )

      file =
        json_response(upload(%{context | site: other}, tmp_file("a.png", "x")), 201)["result"]

      assert refused(context, "delete_upload", %{upload: file["id"]}) =~ "There is no upload"
      assert refused(context, "set_theme_tokens", %{tokens: %{favicon: file["id"]}}) =~ "favicon"
    end
  end
end
