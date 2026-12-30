defmodule MastheadWeb.AdminLive.SiteDashboard do
  use MastheadWeb, :live_view
  on_mount {MastheadWeb.AdminLive.Hooks, :load_site}

  import MastheadWeb.AdminLive.Components
  alias Masthead.{Actions, Content, Realtime}

  @impl true
  def mount(_params, _session, socket) do
    site = socket.assigns.site

    if connected?(socket) do
      Realtime.subscribe(Realtime.content_topic(site.id))
      Realtime.subscribe(Realtime.settings_topic(site.id))
    end

    {:ok, load(socket)}
  end

  defp load(socket) do
    site = socket.assigns.site

    assign(socket,
      posts: Content.list_posts(site.id),
      pages: Content.list_pages(site.id),
      top_action: Actions.top_action(site),
      page_title: site.name
    )
  end

  @impl true
  def handle_info({:realtime, :content, _meta}, socket), do: {:noreply, load(socket)}
  def handle_info({:realtime, :settings}, socket), do: {:noreply, load(socket)}
  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <.shell
      title={@site.name}
      lede={@site.description}
      site={@site}
      current_user={@current_user}
      action_count={@action_count}
      present_users={@present_users}
      flash={@flash}
      active={:overview}
    >
      <:actions>
        <.link navigate={~p"/#{@site.slug}/posts/new"} class="btn btn-primary btn-add">
          <span class="btn-add-icon" aria-hidden="true">+</span>
          <span class="btn-add-label">New post</span>
        </.link>
      </:actions>

      <h2 :if={@top_action} class="section-heading">Pending</h2>
      <.action_card :if={@top_action} action={@top_action} dismissible={false} />

      <h2 class="section-heading">Statistics</h2>

      <section class="metrics">
        <.link navigate={~p"/#{@site.slug}/posts"} class="metric tint-pink">
          <.tile icon="hero-pencil-square" />
          <span class="num">{length(@posts)}</span> posts
        </.link>
        <.link navigate={~p"/#{@site.slug}/posts?tag=published"} class="metric tint-green">
          <.tile icon="hero-globe-alt" />
          <span class="num">{Enum.count(@posts, & &1.published)}</span> published
        </.link>
        <.link navigate={~p"/#{@site.slug}/pages"} class="metric tint-violet">
          <.tile icon="hero-document-text" />
          <span class="num">{length(@pages)}</span> pages
        </.link>
      </section>

      <h2 class="section-heading">Recent posts</h2>

      <div :if={@posts == []} class="empty-state empty-state-illustrated">
        <img src={~p"/images/illustrations/empty-posts.svg"} alt="" class="empty-illustration" />
        <h2>No posts yet</h2>
        <p>
          Create your first post to start publishing. Drafts remain private until you publish them.
        </p>
        <.link navigate={~p"/#{@site.slug}/posts/new"} class="btn btn-primary">+ New post</.link>
      </div>

      <.rows :if={@posts != []} class="tint-pink">
        <.row
          :for={p <- Enum.take(@posts, 5)}
          id={"post-#{p.id}"}
          icon="hero-pencil-square"
          title={p.title}
          navigate={~p"/#{@site.slug}/posts/#{p.id}/edit"}
        >
          <span>/posts/{p.slug}</span>
          <:meta>
            <span class={"pill pill-" <> if(p.published, do: "live", else: "draft")}>
              {if p.published, do: "Published", else: "Draft"}
            </span>
            <.relative_time at={p.updated_at} />
          </:meta>
        </.row>
      </.rows>

      <p :if={length(@posts) > 5} style="margin-top: 0.75rem;">
        <.link navigate={~p"/#{@site.slug}/posts"}>See all posts &rarr;</.link>
      </p>
    </.shell>
    """
  end
end
