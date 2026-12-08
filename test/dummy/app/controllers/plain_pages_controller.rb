# A page that doesn't step through a table's records (no Mensa::TableNavigation): rows linking to it link plainly
class PlainPagesController < ActionController::Base
  def show
    head :ok
  end
end
