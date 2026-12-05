# Puts the zakat result together for one user. Orchestration only: which
# account counts, and how, is the madhhab rule set's job; the hawl check is
# whatever class the rule set names.
class Zakat::Calculator
  # One line of the breakdown. converted_amount is in the family currency and
  # already scaled by percent (the user's share of the account); nil when the
  # line has no amount or no exchange rate. value_date: when the value was last
  # set (Zakat::ValueDates); stale_value: older than stale_value_days before the
  # zakat date. A stale line still counts; the user should update the value.
  Row = Data.define(:line, :converted_amount, :percent, :value_date, :stale_value) do
    def initialize(line:, converted_amount:, percent: BigDecimal(100), value_date: nil, stale_value: false)
      super
    end
  end

  attr_reader :user, :family

  # settings, payments and interest_detector can be passed in by tests.
  # zakat_date: calculate for this due date instead of the current one (past
  # years). upcoming: also estimate the next due date when the current one
  # has passed.
  def initialize(user:, family:, settings: nil, payments: nil, interest_detector: nil, zakat_date: nil, today: Date.current, upcoming: true)
    @user = user
    @family = family
    @settings = settings
    @payments = payments
    @interest_detector = interest_detector || ->(account) { Zakat::InterestDetector.new(account) }
    @zakat_date_override = zakat_date
    @today = today
    @upcoming = upcoming
  end

  def result
    @result ||= with_upcoming(compute)
  end

  private
    attr_reader :interest_detector

    def settings
      @settings ||= Zakat::Settings.new(user)
    end

    def payments
      @payments ||= Zakat::Payments.new(user: user, family: family)
    end

    def currency
      family.primary_currency_code
    end

    attr_reader :today

    # The due date this result is for: the given one, else the latest due
    # date on or before today (the settings date repeats every lunar year).
    def zakat_date
      @zakat_date_override || Zakat::DueDates.new(anchor: settings.zakat_date, today: today).current
    end

    # Before the due date the figures are an estimate from today's values and
    # prices; zakat may be paid early when the madhhab allows it.
    def estimate?
      zakat_date.present? && zakat_date > today
    end

    # Prices and exchange rates exist only up to today.
    def price_date
      estimate? ? today : zakat_date
    end

    def with_upcoming(result)
      return result unless @upcoming && result.zakat_date && !estimate?
      return result if %i[disabled missing_settings].include?(result.status)

      next_date = Zakat::DueDates.new(anchor: zakat_date, today: today).following(zakat_date)
      upcoming = self.class.new(user: user, family: family, settings: @settings, payments: @payments,
        interest_detector: interest_detector, zakat_date: next_date, today: today, upcoming: false).result
      result.with(upcoming: upcoming)
    end

    def zero
      Money.new(0, currency)
    end

    def compute
      return build(:disabled) unless settings.enabled?
      return build(:missing_settings) if settings.nisab_basis.blank? || zakat_date.blank?

      rule_set = Zakat::Madhhab.for(settings.madhhab)
      valuation = Zakat::Valuation.new(as_of: zakat_date)
      accounts, percents = accounts_and_percents(rule_set, valuation)
      value_dates = Zakat::ValueDates.new(accounts: accounts, valuation: valuation)
      rows = accounts.flat_map do |account|
        rule_set.classify(account, settings: settings, valuation: valuation).map do |line|
          dated(to_row(line, percents.fetch(account.id)), value_dates.for(line))
        end
      end

      # Shares come before any figure: an owner who has not set the split of a
      # shared zakatable account, or a member waiting for one, sees the lines
      # and nothing else.
      split = Zakat::OwnershipQuestions.new(user: user, family: family, lines: rows, valuation: valuation, rule_set: rule_set)
      pending_questions = Zakat::Questions.new(user: user, family: family, accounts: accounts, settings: settings, valuation: valuation).pending
      lines_only = { madhhab: settings.madhhab, lines: rows, ownership: percents, pending_questions: pending_questions }
      return build(:needs_ownership, ownership_needed: split.for_owner, **lines_only) if split.for_owner.any?
      return build(:waiting_for_owner, waiting_on: split.waiting_on, **lines_only) if split.waiting_on.any?

      deducts = rule_set.deduct_debts?
      zakatable_total = total(rows, :zakatable)
      deductible_total = deducts ? total(rows, :deductible) : zero
      nisab = Zakat::Nisab.new(basis: settings.nisab_basis, currency: currency, date: price_date)

      hawl_for = ->(basis_nisab) do
        rule_set.hawl_checker.new(
          accounts: hawl_accounts(rows, deducts),
          currency: currency,
          zakat_date: zakat_date,
          nisab_on: ->(date) { date >= price_date ? basis_nisab.threshold : Zakat::Nisab.new(basis: basis_nisab.basis, currency: currency, date: date).threshold },
          prices_until: price_date,
          percents: percents,
          valuation: valuation,
          interest_on: ->(account, date) { interest_detector.call(account).outstanding_interest(as_of: date) },
          interest_accounts: rows.select { |row| row.line.treatment == :purify }.map { |row| row.line.account }.uniq
        )
      end
      hawl = hawl_for.call(nisab)

      base = {
        madhhab: settings.madhhab, lines: rows, ownership: percents,
        gross_assets: gross_assets(accounts, percents, valuation),
        pending_questions: pending_questions,
        zakatable_total: zakatable_total, deductible_total: deductible_total, purify_total: total(rows, :purify),
        nisab: nisab.threshold, nisab_detail: nisab.detail, start_date: hawl.start_date
      }

      # Zakat paid during this hawl already left the balances; adding it back
      # keeps it from being subtracted twice.
      add_back = begin
        payments.paid_between(hawl.start_date, zakat_date)
      rescue Money::ConversionError
        return build(:missing_prices, reason: :missing_exchange_rate, **base)
      end

      net = zakatable_total + add_back - deductible_total
      base = base.merge(add_back: add_back, already_paid: add_back, net: net)

      # The same net under the other nisab basis, so the page can compare.
      other = other_basis(nisab)
      alternative = if other
        other_nisab = Zakat::Nisab.new(basis: other, currency: currency, date: price_date)
        outcome = outcome_for(other_nisab, -> { hawl_for.call(other_nisab) }, net, add_back)
        build(outcome[:status], **base.merge(outcome.except(:status)))
      end

      outcome = outcome_for(nisab, -> { hawl }, net, add_back)
      build(outcome[:status], **base.merge(outcome.except(:status)), alternative: alternative)
    end

    # Status, nisab, hawl and the amounts due for one nisab basis and the same
    # net. The hawl is only built once the nisab has a price.
    def outcome_for(nisab, hawl, net, add_back)
      outcome = { nisab: nisab.threshold, nisab_detail: nisab.detail }
      return outcome.merge(status: :missing_prices, reason: :missing_prices) if nisab.threshold.nil?

      hawl = hawl.call
      outcome[:hawl_detail] = hawl.detail
      unless hawl.complete?
        return outcome.merge(status: hawl.reason == :missing_prices ? :missing_prices : :not_due, reason: hawl.reason)
      end

      zakat_due = net * Zakat::Config.rate
      remaining = zakat_due - add_back
      outcome.merge(status: :due, zakat_due: zakat_due, remaining: remaining.negative? ? zero : remaining)
    end

    # gold <-> silver. Under lower_of_two the other basis is the metal that
    # was not the lower one; nil when a price is missing to tell.
    def other_basis(nisab)
      case nisab.basis
      when "gold_85g" then "silver_595g"
      when "silver_595g" then "gold_85g"
      when "lower_of_two"
        gold = Zakat::Nisab.new(basis: "gold_85g", currency: currency, date: price_date).threshold
        silver = Zakat::Nisab.new(basis: "silver_595g", currency: currency, date: price_date).threshold
        (gold <= silver ? "silver_595g" : "gold_85g") if gold && silver
      end
    end

    # Hanafi: each owner pays on their own share. A rule set without the
    # policy yet is treated the same until the rules branch adds it.
    # Only accounts that held a value on the zakat date count, whatever their
    # status today; deleted accounts never do.
    def accounts_and_percents(rule_set, valuation)
      policy = rule_set.respond_to?(:joint_ownership_policy) ? rule_set.joint_ownership_policy : :each_owner_own_share

      if policy == :each_owner_own_share
        ownership = Zakat::Ownership.new(user: user, family: family)
        accounts, percents = ownership.accounts, ownership.percents
      else
        accounts = family.accounts.historical.where(owner_id: user.id).includes(:accountable).order(:name).to_a
        percents = accounts.to_h { |account| [ account.id, BigDecimal(100) ] }
      end

      valuation.preload(accounts)
      existed = accounts.select { |account| valuation.existed?(account) }
      [ existed, percents.slice(*existed.map(&:id)) ]
    end

    # A missing rate never counts as zero: the line waits for an answer instead.
    def to_row(line, percent)
      return Row.new(line: line, converted_amount: nil, percent: percent) if line.amount.nil?

      converted = line.amount.exchange_to(currency, date: price_date) * (percent / 100)
      Row.new(line: line, converted_amount: converted, percent: percent)
    rescue Money::ConversionError
      Row.new(
        line: line.with(treatment: :needs_answer, reason: :missing_exchange_rate, question_key: :missing_exchange_rate),
        converted_amount: nil,
        percent: percent
      )
    end

    def dated(row, value_date)
      return row unless value_date

      row.with(value_date: value_date, stale_value: value_date < price_date - Zakat::Config.stale_value_days)
    end

    def total(rows, treatment)
      rows.select { |row| row.line.treatment == treatment && row.converted_amount }
          .sum(zero) { |row| row.converted_amount }
    end

    # Every asset account's value on the zakat date, before any rule, as the
    # starting number. nil when a value has no exchange rate.
    def gross_assets(accounts, percents, valuation)
      assets = accounts.select { |account| account.classification == "asset" }

      assets.sum(zero) do |account|
        valuation.balance(account).exchange_to(currency, date: price_date) * (percents.fetch(account.id) / 100)
      end
    rescue Money::ConversionError
      nil
    end

    # The hawl reads whole-account daily balances, so an account counts as
    # zakatable when any of its lines is.
    def hawl_accounts(rows, deducts)
      rows.each_with_object({}) do |row, accounts|
        account = row.line.account
        case row.line.treatment
        when :zakatable then accounts[account] = :zakatable
        when :deductible then accounts[account] ||= :deductible if deducts
        end
      end
    end

    def build(status, **attrs)
      return Zakat::Result.new(status: status, **attrs) if status == :disabled

      rule_set = Zakat::Madhhab.for(settings.madhhab) if settings.madhhab
      Zakat::Result.new(
        status: status, zakat_date: zakat_date,
        estimate: estimate?,
        next_due_date: (Zakat::DueDates.new(anchor: zakat_date, today: today).following(zakat_date) if zakat_date),
        early_payment: rule_set.respond_to?(:allows_early_payment?) ? rule_set.allows_early_payment? : false,
        **attrs
      )
    end
end
