module Zakat
  # Zakat for years that were not paid. Walks the daily balances to find each
  # hawl (from the first day wealth reached nisab, each next year starting on
  # the previous zakat date) and calculates each year on its own zakat date,
  # with the values of that date. Unpaid zakat of one year is not deducted
  # from the next (product owner's decision).
  class PastYears
    MAX_YEARS = 30

    Year = Data.define(:start_date, :zakat_date, :result)

    attr_reader :user, :family, :count, :today

    def initialize(user:, family:, count:, today: Date.current)
      @user = user
      @family = family
      @count = count.to_i.clamp(1, MAX_YEARS)
      @today = today
    end

    # The last `count` completed years, oldest first.
    def years
      @years ||= hawls.select(&:complete).last(count).map do |hawl|
        result = Zakat::Calculator.new(user: user, family: family, zakat_date: hawl.zakat_date, today: today, upcoming: false).result
        Year.new(start_date: hawl.start_date, zakat_date: hawl.zakat_date, result: result)
      end
    end

    # Sum of what is still owed for the years that are due; nil when a year
    # cannot be worked out (missing prices, shares or answers).
    def total_remaining
      return nil if years.any? { |year| !%i[due not_due].include?(year.result.status) }

      years.select { |year| year.result.status == :due }
        .sum(Money.new(0, family.primary_currency_code)) { |year| year.result.remaining }
    end

    private
      def hawls
        Zakat::FirstZakatDate.new(user: user, family: family, today: today).hawls
      end
  end
end
