# Hanafi hawl: the year is complete when net wealth is at or above nisab on
# the first and the last day. Dipping below nisab in between does not break
# it; only the zakatable total reaching zero does. Money received mid-year
# joins the year, so no per-deposit tracking is needed.
#
# accounts: { account => :zakatable | :deductible }. The calculator only
# passes deductible accounts when the rule set deducts debts.
# nisab_on: ->(date) { Money | nil }
# percents: { account_id => the user's current share in percent } (100 when absent)
# valuation: the Zakat::Valuation for the zakat date; the last day takes its
# value from it, so a line and the hawl never disagree.
# interest_on: ->(account, date) { Money in the account currency }, the
# interest still held in an account the rules mark for purification. It is
# not the user's money, so it comes off the net on the first and last day.
#
# Reads the daily end_balance rows that Balance::Materializer maintains; a day
# without a row carries the account's previous row forward, and a day before
# the account's first row counts as zero.
class Zakat::Madhhab::Hanafi::Hawl
  attr_reader :accounts, :currency, :zakat_date

  # prices_until: the last day with prices (today, for an estimate of a
  # future zakat date); later days are converted at that day's rates.
  def initialize(accounts:, currency:, zakat_date:, nisab_on:, percents: {}, valuation: nil, interest_on: nil, interest_accounts: [], prices_until: nil)
    @prices_until = prices_until
    @accounts = accounts
    @valuation = valuation
    @currency = currency
    @zakat_date = zakat_date
    @nisab_on = nisab_on
    @percents = percents
    @interest_on = interest_on
    @interest_accounts = interest_accounts
  end

  def start_date
    zakat_date - Zakat::Config.lunar_year_days
  end

  def complete?
    reason.nil?
  end

  def reason
    evaluate
    @reason
  end

  def detail
    evaluate
    {
      net_at_start: @net_at_start,
      nisab_at_start: @nisab_at_start,
      net_at_end: @net_at_end,
      nisab_at_end: @nisab_at_end,
      reached_zero_on: @reached_zero_on
    }
  end

  private
    def evaluate
      return if @evaluated
      @evaluated = true

      walk_days
      @nisab_at_start = @nisab_on.call(start_date)
      @nisab_at_end = @nisab_on.call(zakat_date)

      @reason =
        if @missing_rate || @nisab_at_start.nil? || @nisab_at_end.nil?
          :missing_prices
        elsif @net_at_start < @nisab_at_start
          :below_nisab_at_start
        elsif @reached_zero_on
          :reached_zero
        elsif @net_at_end < @nisab_at_end
          :below_nisab_at_end
        end
    end

    def walk_days
      rows = rows_by_account
      cursors = Hash.new(0)
      latest = {}

      (start_date..zakat_date).each do |day|
        zakatable = Money.new(0, currency)
        deductible = Money.new(0, currency)

        accounts.each do |account, treatment|
          account_rows = rows[account.id] || []
          while cursors[account.id] < account_rows.size && account_rows[cursors[account.id]].first <= day
            latest[account.id] = account_rows[cursors[account.id]].last
            cursors[account.id] += 1
          end

          amount = day == zakat_date && @valuation ? @valuation.balance(account).amount : (latest[account.id] || 0)
          if (day == start_date || day == zakat_date) && @interest_accounts.include?(account)
            held = interest(account, day)
            return @missing_rate = true if held.nil?
            amount -= held
          end
          value = convert(amount * share(account), account.currency, day)
          return @missing_rate = true if value.nil?

          if treatment == :deductible
            deductible += value
          else
            zakatable += value
          end
        end

        net = zakatable - deductible
        @net_at_start = net if day == start_date
        @net_at_end = net if day == zakat_date
        @reached_zero_on ||= day if day > start_date && !zakatable.positive?
      end
    end

    # One query: every row inside the year, plus each account's last row
    # before it so the first day has a value to carry forward.
    def rows_by_account
      ids = accounts.keys.map(&:id)
      return {} if ids.empty?

      Balance
        .joins(:account)
        .where(account_id: ids)
        .where("balances.currency = accounts.currency")
        .where(
          "balances.date BETWEEN :start AND :end OR balances.date = (" \
          "SELECT MAX(prior.date) FROM balances prior " \
          "WHERE prior.account_id = balances.account_id AND prior.currency = balances.currency AND prior.date < :start)",
          start: start_date, end: zakat_date
        )
        .order("balances.date")
        .pluck("balances.account_id", "balances.date", "balances.end_balance")
        .group_by(&:first)
        .transform_values { |list| list.map { |(_, date, value)| [ date, value ] } }
    end

    def share(account)
      @percents.fetch(account.id, BigDecimal(100)) / 100
    end

    # Interest held in the account on that day, in the account currency; nil
    # when an interest entry has no exchange rate.
    def interest(account, day)
      held = @interest_on&.call(account, day)
      held ? held.amount : 0
    rescue Money::ConversionError
      nil
    end

    def convert(amount, from_currency, day)
      return Money.new(amount, currency) if from_currency == currency

      rate = rate_on(from_currency, [ day, @prices_until ].compact.min)
      rate && Money.new(amount * rate, currency)
    end

    def rate_on(from_currency, day)
      @rates ||= {}
      key = [ from_currency, day ]
      return @rates[key] if @rates.key?(key)

      @rates[key] = begin
        Money.new(1, from_currency).exchange_to(currency, date: day).amount
      rescue Money::ConversionError
        nil
      end
    end
end
