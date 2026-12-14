Rails.application.routes.draw do
  root to: "users#index"
  resources :users
  resources :customers
  resources :plain_pages, only: :show
  resources :accounts, only: %i[index show]
  resources :search_only_users, only: :index
  resources :slow_users, only: :index
  resources :headerless_users, only: :index
  resources :scoped_users, only: :index
  resources :admin_users, only: :index
  resources :customer_users, only: :index
  resources :non_custom_view_users, only: :index
  resources :no_views_users, only: :index
  resources :default_filtered_users, only: :index
  resources :users_export_with_password, only: :index
  resources :form_embedded_users, only: %i[index create]
  resource :sheet, only: %i[show create]
  get "sheet/rows", to: "sheets#rows", as: :sheet_rows

  mount Mensa::Engine => "/mensa"
end
