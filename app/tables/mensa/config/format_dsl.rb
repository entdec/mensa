module Mensa::Config
  class FormatDsl
    include DslLogic

    option :time_zone, default: -> { Time.zone }
    # With format :relative: how long ago (or ahead) a time is shown relative,
    # "3 hours ago" (a week by default); further off it shows its date
    option :within
  end
end
