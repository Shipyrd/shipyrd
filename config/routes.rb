Rails.application.routes.draw do
  get "up", to: ->(env) {
    ActiveRecord::Migrator.current_version

    [200, {}, [""]]
  }

  mount MissionControl::Jobs::Engine, at: "/jobs"

  constraints(Constraints::SystemAdminConstraint.new) do
    mount Blazer::Engine, at: "/blazer"
  end

  namespace :incoming do
    post "honeybadger/:token", action: :create, controller: :honeybadger, as: :honeybadger
    post "rollbar/:token", action: :create, controller: :rollbar, as: :rollbar
    post "appsignal/:token", action: :create, controller: :appsignal, as: :appsignal
    post "stripe", action: :create, controller: :stripe, as: :stripe
    post "slack", action: :create, controller: :slack, as: :slack
  end

  resources :email_verifications, only: %i[new show create]
  resources :unsubscribes, only: %i[show update]
  resources :users
  resources :organizations, only: %i[new create edit update] do
    member do
      post :switch
      delete :disconnect_slack
    end
  end
  resource :session
  namespace :api, defaults: {format: :json} do
    get "me", to: "me#show"

    # Destination names can contain dots ("eu.production"), which Rails would
    # otherwise read as a format extension. "default" names the blank destination.
    scope "applications/:application_slug/destinations/:destination_name",
      constraints: {destination_name: /[^\/]+/} do
      put "lock", to: "locks#create", as: :destination_lock
      delete "lock", to: "locks#destroy"
    end
  end
  resources :invite_links
  resources :deploys
  get "billing/setup", to: "billing#setup", as: :billing_setup
  get "billing/checkout", to: "billing#checkout", as: :billing_checkout

  namespace :oauth do
    get "authorize/:provider", action: :authorize, as: :authorize
    get "callback/:provider", action: :callback, as: :callback
  end

  resources :applications do
    member do
      get :setup
      patch :move_up
      patch :move_down
    end
    resources :channels, only: %i[edit update destroy]
    resources :webhooks, only: %i[new create]
    resources :incoming_webhooks, only: %i[new create destroy]
    resources :destinations do
      member do
        patch "lock"
        put "lock"
        delete "unlock"
        get "badge/deploy", action: :deploy, controller: "badge", as: :badge_deploy
        get "badge/lock", action: :lock, controller: "badge", as: :badge_lock
        get "deploys", action: :deploys, as: :deploys
      end
    end
  end

  root "applications#index"
end
