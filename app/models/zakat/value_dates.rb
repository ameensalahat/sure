module Zakat
  # When the value behind a line was last set, so old values can be flagged
  # for the user to update: the latest valuation entry for Property, Vehicle
  # and Other Asset accounts, and the latest real (not carried forward) price
  # for holdings. nil when the value has no such date, as for cash and for
  # balances built from transactions. Each table is read once.
  class ValueDates
    MANUAL_TYPES = %w[Property Vehicle OtherAsset].freeze
    HOLDING_PARTS = %i[precious_metal_holdings remaining_holdings].freeze

    def initialize(accounts:, valuation:)
      @accounts = accounts
      @valuation = valuation
    end

    def for(line)
      return price_dates[line.security.id] if line.security
      return valuation_dates[line.account.id] if MANUAL_TYPES.include?(line.account.accountable_type)
      return holdings_date(line.account) if holdings_line?(line)

      nil
    end

    private
      attr_reader :accounts, :valuation

      def valuation_dates
        @valuation_dates ||= Entry
          .where(account_id: accounts.select { |account| MANUAL_TYPES.include?(account.accountable_type) }.map(&:id))
          .where(entryable_type: "Valuation", excluded: false)
          .where("entries.date <= ?", valuation.as_of)
          .group(:account_id)
          .maximum(:date)
      end

      def price_dates
        @price_dates ||= Security::Price
          .where(security_id: accounts.flat_map { |account| valuation.holdings(account).map(&:security_id) }.uniq)
          .where(carried_forward: false)
          .where("security_prices.date <= ?", valuation.as_of)
          .group(:security_id)
          .maximum(:date)
      end

      # A line summing holdings is as old as its oldest price.
      def holdings_date(account)
        valuation.holdings(account).filter_map { |holding| price_dates[holding.security_id] }.min
      end

      def holdings_line?(line)
        HOLDING_PARTS.any? { |part| line.label == I18n.t("zakat.line_parts.#{part}", name: line.account.name) }
      end
  end
end
