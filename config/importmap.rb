pin "mensa", to: "mensa/application.js", preload: true
pin "@hotwired/turbo-rails", to: "turbo.min.js", preload: true
pin "@hotwired/stimulus", to: "stimulus.min.js", preload: true
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js", preload: true
pin_all_from Mensa::Engine.root.join("app/javascript/mensa/controllers"), under: "mensa/controllers", to: "mensa/controllers", preload: false
pin_all_from Mensa::Engine.root.join("app/components/mensa"), under: "mensa/components", to: "mensa", preload: false
pin_all_from Mensa::Engine.root.join("app/javascript/mensa/sheet"), under: "mensa/sheet", to: "mensa/sheet", preload: false
pin "@rails/request.js", to: "@rails--request.js.js" # @0.0.9
