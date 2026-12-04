# Puts the zakat result together for one user. Orchestration only: which
# account counts, and how, is the madhhab rule set's job; the hawl check is
# whatever class the rule set names.
class Zakat::Calculator
  # One line of the breakdown with its amount in the family currency.
  # converted_amount is nil when the line has no amount or no rate.
  Row = Data.define(:line, :converted_amount)

  attr_reader :user, :family

  def initialize(user:, family:, settings: nil, payments: nil)
    @user = user
    @family = family
    @settings = settings
    @payments = payments
  end

  def result
    @result ||= compute
  end

  private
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

    def compute
      return build(:disabled) unless settings.enabled?
      return build(:missing_settings) if settings.nisab_basis.blank? || zakat_date.blank?

      rule_set = Zakat::Madhhab.for(settings.madhhab)
      rows = owned_accounts.flat_map { |account| rule_set.classify(account, settings: settings) }.map { |line| to_row(line) }

      deducts = rule_set.deduct_debts?
      zakatable = total(rows, :zakatable)
      deductible = total(rows, :deductible)
      net = deducts ? zakatable - deductible : zakatable

      nisab = Zakat::Nisab.new(basis: settings.nisab_basis, currency: currency, date: zakat_date)
      base = { madhhab: settings.madhhab, lines: rows, net: net, nisab: nisab.threshold, nisab_detail: nisab.detail }
      return build(:missing_prices, reason: :missing_prices, **base) if nisab.threshold.nil?

      hawl = rule_set.hawl_checker.new(
        accounts: hawl_accounts(rows, deducts),
        currency: currency,
        zakat_date: zakat_date,
        nisab_on: ->(date) { date == zakat_date ? nisab.threshold : Zakat::Nisab.new(basis: settings.nisab_basis, currency: currency, date: date).threshold }
      )
      base = base.merge(start_date: hawl.start_date, hawl_detail: hawl.detail)

      unless hawl.complete?
        status = hawl.reason == :missing_prices ? :missing_prices : :not_due
        return build(status, reason: hawl.reason, **base)
      end

      zakat_due = net * Zakat::Config.rate
      already_paid = begin
        payments.paid_between(hawl.start_date, zakat_date)
      rescue Money::ConversionError
        return build(:missing_prices, reason: :missing_exchange_rate, zakat_due: zakat_due, **base)
      end
      remaining = zakat_due - already_paid
      remaining = Money.new(0, currency) if remaining.negative?

      build(:due, zakat_due: zakat_due, already_paid: already_paid, remaining: remaining, **base)
    end

    # Ownership decides whose zakat it is; sharing and include_in_finances don't.
    def owned_accounts
      family.accounts.visible.where(owner_id: user.id).includes(:accountable).order(:name)
    end

    # A missing rate never counts as zero: the line waits for an answer instead.
    def to_row(line)
      return Row.new(line: line, converted_amount: nil) if line.amount.nil?

      Row.new(line: line, converted_amount: line.amount.exchange_to(currency, date: zakat_date))
    rescue Money::ConversionError
      Row.new(
        line: line.with(treatment: :needs_answer, reason: :missing_exchange_rate, question_key: :missing_exchange_rate),
        converted_amount: nil
      )
    end

    def total(rows, treatment)
      rows.select { |row| row.line.treatment == treatment && row.converted_amount }
          .sum(Money.new(0, currency)) { |row| row.converted_amount }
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
      Zakat::Result.new(
        status: status,
        reason: attrs[:reason],
        madhhab: attrs[:madhhab],
        lines: attrs[:lines] || [],
        net: attrs[:net],
        nisab: attrs[:nisab],
        zakat_due: attrs[:zakat_due],
        already_paid: attrs[:already_paid],
        remaining: attrs[:remaining],
        start_date: attrs[:start_date],
        zakat_date: status == :disabled ? nil : zakat_date,
        nisab_detail: attrs[:nisab_detail],
        hawl_detail: attrs[:hawl_detail]
      )
    end
end
