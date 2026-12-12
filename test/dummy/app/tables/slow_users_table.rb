# frozen_string_literal: true

# A table whose rows take a second to come, to see what it shows until then
# (/slow_users)
class SlowUsersTable < Mensa::Base
  model User

  column(:first_name)
  column(:last_name)
  column(:email)

  order email: :asc

  scope do
    sleep 1
    User.all
  end
end
