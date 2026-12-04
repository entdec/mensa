# frozen_string_literal: true

# Users with a column hidden until it's chosen in the column customizer
class UsersWithHiddenColumnTable < Mensa::Base
  definition do
    model User

    column(:first_name)
    column(:last_name)
    column(:email) do
      visible false
    end
  end
end
