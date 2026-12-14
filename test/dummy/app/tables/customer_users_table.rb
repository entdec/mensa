# frozen_string_literal: true

# A table shown in the context of a customer, params[:customer_id]: without
# it the table has no rows. Used to check that the params reach every place
# the table is rebuilt (filters, exports, views, row actions).
class CustomerUsersTable < Mensa::Base
  model User

  param :customer_id, label: ->(id) { Customer.find(id).name }
  params_required true

  column(:first_name)
  column(:last_name)
  column(:email)
  column(:role) do
    filter do
      collection -> { User.ROLES }
    end
  end

  action :promote do
    title "Make admin"
    show ->(user) { user.role != "admin" }
    process do |user|
      user.update!(role: "admin")
    end
  end

  batch :make_guests do
    title "Make guests"
    confirm "Make the selected users guests?"
    process do |users|
      users.each { |user| user.update!(role: "guest") }
    end
  end

  batch :remove do
    show ->(table) { false }
    process { |users| users.each(&:destroy!) }
  end

  scope { User.all }
end
