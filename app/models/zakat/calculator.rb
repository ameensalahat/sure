# Puts the zakat result together for one user. Orchestration only: which
# account counts, and how, is the madhhab rule set's job; the hawl check is
# whatever class the rule set names.
class Zakat::Calculator
  # One line of the breakdown. converted_amount is in the family currency and
  # already scaled by percent (the user's share of the account); nil when the
  # line has no amount or no exchange rate.
  Row = Data.define(:line, :converted_amount, :percent) do
    def initialize(line:, converted_amount:, percent: BigDecimal(100))
      super
    end
  end

  attr_reader :user, :family

  # settings, payments and interest_detector can be passed in by tests.
  def initialize(user:, family:, settings: nil, payments: nil, interest_detector: nil)
    @user = user
    @family = family
    @settings = settings
    @payments = payments
    @interest_detector = interest_detector || ->(account) { Zakat::InterestDetector.new(account) }
  end

  def result
    @result ||= compute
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

    def zakat_date
      settings.zakat_date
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
      rows = accounts.flat_map do |account|
        rule_set.classify(account, settings: settings, valuation: valuation).map { |line| to_row(line, percents.fetch(account.id)) }
      end

      deducts = rule_set.deduct_debts?
      zakatable_total = total(rows, :zakatable)
      deductible_total = deducts ? total(rows, :deductible) : zero
      nisab = Zakat::Nisab.new(basis: settings.nisab_basis, currency: currency, date: zakat_date)

      hawl = rule_set.hawl_checker.new(
        accounts: hawl_accounts(rows, deducts),
        currency: currency,
        zakat_date: zakat_date,
        nisab_on: ->(date) { date == zakat_date ? nisab.threshold : Zakat::Nisab.new(basis: settings.nisab_basis, currency: currency, date: date).threshold },
        percents: percents,
        valuation: valuation,
        interest_on: ->(account, date) { interest_detector.call(account).outstanding_interest(as_of: date) },
        interest_accounts: rows.select { |row| row.line.treatment == :purify }.map { |row| row.line.account }.uniq
      )

      base = {
        madhhab: settings.madhhab, lines: rows, ownership: percents,
        gross_assets: gross_assets(accounts, percents, valuation),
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
      return build(:missing_prices, reason: :missing_prices, **base) if nisab.threshold.nil?

      base = base.merge(hawl_detail: hawl.detail)
      unless hawl.complete?
        status = hawl.reason == :missing_prices ? :missing_prices : :not_due
        return build(status, reason: hawl.reason, **base)
      end

      zakat_due = net * Zakat::Config.rate
      remaining = zakat_due - add_back
      remaining = zero if remaining.negative?

      build(:due, zakat_due: zakat_due, remaining: remaining, **base)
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

      converted = line.amount.exchange_to(currency, date: zakat_date) * (percent / 100)
      Row.new(line: line, converted_amount: converted, percent: percent)
    rescue Money::ConversionError
      Row.new(
        line: line.with(treatment: :needs_answer, reason: :missing_exchange_rate, question_key: :missing_exchange_rate),
        converted_amount: nil,
        percent: percent
      )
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
        valuation.balance(account).exchange_to(currency, date: zakat_date) * (percents.fetch(account.id) / 100)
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
      Zakat::Result.new(status: status, zakat_date: (zakat_date unless status == :disabled), **attrs)
    end
end
