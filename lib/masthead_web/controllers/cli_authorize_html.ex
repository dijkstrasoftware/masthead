defmodule MastheadWeb.CliAuthorizeHTML do
  use MastheadWeb, :html

  def new(assigns) do
    ~H"""
    <.auth_layout
      eyebrow="Masthead CLI"
      title="Build your site from the command line, or let your AI agent do it."
      current_user={@current_user}
    >
      <h1>Log in the CLI?</h1>
      <p class="auth-sub">
        The Masthead command line
        <span :if={@request.device != ""}>on <strong>{@request.device}</strong></span>
        wants to work as <strong>{@current_user.email}</strong>.
      </p>
      <p class="auth-sub">
        It, and any AI agent using it, can create sites and change the themes, pages, posts and
        files of every site you're a member of. Only continue if you just ran
        <code>masthead login</code>
        yourself.
      </p>

      <form action={~p"/cli/authorize"} method="post" id="cli-authorize">
        <input type="hidden" name="_csrf_token" value={Phoenix.Controller.get_csrf_token()} />
        <input type="hidden" name="port" value={@request.port} />
        <input type="hidden" name="state" value={@request.state} />
        <input type="hidden" name="code_challenge" value={@request.code_challenge} />
        <button type="submit" name="decision" value="allow">Log in the CLI</button>
        <button type="submit" name="decision" value="deny" class="auth-secondary">Cancel</button>
      </form>

      <p class="meta">You can log it out again under <a href={~p"/account"}>Account</a>.</p>
    </.auth_layout>
    """
  end

  def invalid(assigns) do
    ~H"""
    <.auth_layout eyebrow="Masthead CLI" title="This link doesn't work." current_user={@current_user}>
      <h1>Nothing to log in</h1>
      <p class="auth-sub">
        This page only works from the address <code>masthead login</code> gives you. Run it again.
      </p>
    </.auth_layout>
    """
  end
end
