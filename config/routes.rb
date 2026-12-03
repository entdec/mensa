Mensa::Engine.routes.draw do
  resources :tables do
    scope module: :tables do
      resources :filters
      resources :views, only: [:create, :update, :destroy]
      resources :batch_actions, only: [:new, :create]
      post "row_actions/:name/:record_id", to: "row_actions#create", as: :row_action
      resources :rows, only: [:update]
      post "commands/:name/:record_id", to: "commands#create", as: :command
      resources :exports, only: [:index, :create, :destroy] do
        member do
          get :download
        end
      end
    end
  end
end
