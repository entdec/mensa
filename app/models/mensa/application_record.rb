module Mensa
  class ApplicationRecord < ActiveRecord::Base
    self.abstract_class = true

    # Mensa's ids are UUIDs. PostgreSQL makes them itself, the other databases
    # store them as text and get them from here.
    before_create { self.id ||= SecureRandom.uuid if self.class.columns_hash[self.class.primary_key]&.type == :string }
  end
end
