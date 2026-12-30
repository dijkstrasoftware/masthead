defmodule MastheadWeb.PublicRouter do
  @moduledoc """
  Router for site-on-subdomain requests. Dispatched to by the Endpoint when
  `MastheadWeb.Plugs.Subdomain` has resolved a site.
  """
  use MastheadWeb, :router

  pipeline :public do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_secure_browser_headers
  end

  scope "/", MastheadWeb do
    get "/robots.txt", PublicSeoController, :robots
    get "/sitemap.xml", PublicSeoController, :sitemap
    get "/llms.txt", PublicSeoController, :llms
  end

  scope "/", MastheadWeb do
    pipe_through :public

    get "/", PublicController, :index
    get "/search", PublicController, :search
    get "/_masthead/no-track", PublicController, :no_track
    get "/posts/:slug", PublicController, :show_post
    get "/products", PublicModuleController, :products
    get "/products/:slug", PublicModuleController, :product
    get "/forms/:slug", PublicModuleController, :form
    post "/forms/:slug", PublicModuleController, :submit
    get "/shop/cart", ShopController, :cart
    post "/shop/cart", ShopController, :change
    post "/shop/cart/add", ShopController, :add
    get "/shop/orders/:token", ShopController, :order
    get "/book", BookingController, :index
    get "/book/:service", BookingController, :service
    post "/book/:service", BookingController, :book
    get "/bookings/:token", BookingController, :show
    post "/bookings/:token/cancel", BookingController, :cancel
    get "/bookings/:token/calendar", BookingController, :calendar
    get "/:slug", PublicController, :show_page
  end
end
