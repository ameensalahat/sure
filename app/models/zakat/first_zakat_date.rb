module Zakat
  # Suggests a first zakat date for a user who has none yet. Walks the daily
  # balances from the earliest one and finds the first Hanafi hawl that
  # completes: net at or above nisab on its first and last day, zakatable
  # wealth never reaching zero in between (a zero starts the search over).
  #
  # Accounts count as the rules classify them on `today`, at the user's
  # share; held interest is not taken out. An account without an exchange
  # rate on a day is not counted that day. A hawl still running gives its
  # future end date with complete: false. nil without a nisab basis, a
  # zakatable account or a nisab price.
  #
  # Read only and never asks a provider: one query for the balances and one
  # per metal price. Gold/silver prices carry forward up to the same 5 days
  # Sure uses for a missing rate.
  class FirstZakatDate
    Suggestion = Data.define(:start_date, :zakat_date, :complete)

    attr_reader :user, :family, :today

    def initialize(user:, family:, settings: nil, today: Date.current)
      @user = user
      @family = family
      @settings = settings
      @today = today
    end

    def suggestion
      hawls.first
    end

    # Every hawl from the first balance to today, oldest first: complete ones,
    # each starting on the previous one's zakat date while wealth stays at
    # nisab, then the one still running (complete: false), if any.
    def hawls
      @hawls ||= find || []
    end

    private
      def settings
        @settings ||= Zakat::Settings.new(user)
      end

      def currency
        family.primary_currency_code
      end

      def year
        Zakat::Config.lunar_year_days
      end

      def find
        return nil if settings.nisab_basis.blank?

        accounts = classified_accounts
        return nil unless accounts.values.include?(:zakatable)

        rows = rows_by_account(accounts.keys)
        first_day = rows.values.flat_map { |list| list.map(&:first) }.min
        return nil unless first_day

        walk(accounts, rows, first_day)
      end

      def walk(accounts, rows, first_day)
        cursors = Hash.new(0)
        latest = {}
        start = nil
        found = []
        breaks_below_nisab = rule_set.respond_to?(:hawl_breaks_below_nisab?) && rule_set.hawl_breaks_below_nisab?

        (first_day..today).each do |day|
          zakatable = BigDecimal(0)
          deductible = BigDecimal(0)

          accounts.each do |account, treatment|
            list = rows[account.id] || []
            while cursors[account.id] < list.size && list[cursors[account.id]].first <= day
              latest[account.id] = list[cursors[account.id]].last
              cursors[account.id] += 1
            end

            # No exchange rate that day: not counted, as the calculator
            # leaves such a line uncounted.
            value = convert((latest[account.id] || 0) * share(account), account.currency, day)
            next if value.nil?

            treatment == :deductible ? deductible += value : zakatable += value
          end

          net = zakatable - deductible
          nisab = nisab_on(day)

          if start
            if !zakatable.positive? || (breaks_below_nisab && !(nisab && net >= nisab))
              start = nil
            elsif day == start + year
              if nisab && net >= nisab
                found << Suggestion.new(start_date: start, zakat_date: day, complete: true)
                start = day
              else
                start = nil
              end
            end
          end
          start ||= day if nisab && zakatable.positive? && net >= nisab
        end

        found << Suggestion.new(start_date: start, zakat_date: start + year, complete: false) if start
        found
      end

      # { account => :zakatable | :deductible } as the rules classify them
      # today. An account is zakatable when any of its lines is.
      def rule_set
        @rule_set ||= Zakat::Madhhab.for(settings.madhhab)
      end

      def classified_accounts
        accounts = ownership.accounts
        valuation = Zakat::Valuation.new(as_of: today, accounts: accounts)

        accounts.each_with_object({}) do |account, result|
          treatments = rule_set.classify(account, settings: settings, valuation: valuation).map(&:treatment)
          if treatments.include?(:zakatable)
            result[account] = :zakatable
          elsif treatments.include?(:deductible) && rule_set.deduct_debts?
            result[account] = :deductible
          end
        end
      end

      def ownership
        @ownership ||= Zakat::Ownership.new(user: user, family: family)
      end

      def share(account)
        ownership.percent_for(account) / 100
      end

      def rows_by_account(accounts)
        Balance
          .joins(:account)
          .where(account_id: accounts.map(&:id))
          .where("balances.currency = accounts.currency")
          .where("balances.date <= ?", today)
          .order("balances.date")
          .pluck("balances.account_id", "balances.date", "balances.end_balance")
          .group_by(&:first)
          .transform_values { |list| list.map { |(_, date, value)| [ date, value ] } }
      end

      def nisab_on(day)
        gold = threshold(:gold, day)
        silver = threshold(:silver, day)

        case settings.nisab_basis
        when "gold_85g" then gold
        when "silver_595g" then silver
        when "lower_of_two" then [ gold, silver ].min if gold && silver
        end
      end

      def threshold(metal, day)
        rate = rate_on(metal == :gold ? "XAU" : "XAG", day)
        rate && rate / Zakat::Config.troy_ounce_grams * Zakat::Config.nisab_grams(metal)
      end

      def convert(amount, from_currency, day)
        return amount if from_currency == currency

        rate = rate_on(from_currency, day)
        rate && amount * rate
      end

      # The stored rate on the day, or the nearest one up to 5 days before.
      def rate_on(from_currency, day)
        @rates ||= {}
        @rates[from_currency] ||= ExchangeRate
          .where(from_currency: from_currency, to_currency: currency)
          .where("rate > 0")
          .where("date <= ?", today)
          .order(:date)
          .pluck(:date, :rate)

        list = @rates[from_currency]
        after = list.bsearch_index { |(date, _)| date > day } || list.size
        return nil if after.zero?

        date, rate = list[after - 1]
        rate if date >= day - ExchangeRate::Provided::NEAREST_RATE_LOOKBACK_DAYS
      end
  end
end
