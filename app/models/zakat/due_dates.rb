module Zakat
  # The zakat due dates follow each other one lunar year apart, starting
  # from the date in the settings. `current` is the latest due date on or
  # before today, or the first one while it is still ahead.
  class DueDates
    attr_reader :anchor, :today

    def initialize(anchor:, today: Date.current)
      @anchor = anchor
      @today = today
    end

    def current
      return anchor if anchor.nil? || anchor >= today

      anchor + ((today - anchor).to_i / year) * year
    end

    def following(date) = date + year

    private
      def year = Zakat::Config.lunar_year_days
  end
end
