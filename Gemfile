source "https://rubygems.org"
git_source(:github) { |repo| "https://github.com/#{repo}.git" }
git_source(:entdec) { |repo_name| "git@github.com:entdec/#{repo_name}.git" }

# Specify your gem's dependencies in mensa.gemspec.
gemspec

# The dummy app's database; apps bring their own adapter
gem "pg", ">= 1.6"
gem "puma"
gem "sprockets-rails"
gem "pry"
gem "capybara", "~> 3.40"
gem "selenium-webdriver", "~> 4.17"

gem "debug"
gem "overmind", require: false
gem "rack-mini-profiler"
gem "rails-i18n"

group :development, :test do
  # Mensa::Adapters::Sqlite is tested against an in-memory database
  gem "sqlite3"
  # And Mensa::Adapters::Mysql against the devcontainer's MySQL
  gem "trilogy"
  gem "standard", require: false
  gem "rubocop-rails", require: false
  gem "ruby-lsp", require: false
  gem "ruby-lsp-rails", require: false
end

source "https://rubygems.pkg.github.com/entdec" do
  gem "shipkit"
end
