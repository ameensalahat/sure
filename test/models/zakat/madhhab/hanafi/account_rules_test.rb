require "test_helper"

class Zakat::Madhhab::Hanafi::AccountRulesTest < ActiveSupport::TestCase
  # Stands in for Agent E's Zakat::Valuation: the values each account had on
  # the zakat date, set by the test independently of the account's balance.
  class ValuationStub
    attr_accessor :as_of

    def initialize(as_of:)
      @as_of = as_of
      @values = {}
    end

    def set(account, balance:, cash_balance: 0)
      @values[account.id] = { balance: balance, cash_balance: cash_balance, holdings: [] }
    end

    def add_holding(account, holding)
      @values.fetch(account.id)[:holdings] << holding
    end

    def balance(account) = Money.new(@values.fetch(account.id)[:balance], account.currency)
    def cash_balance(account) = Money.new(@values.fetch(account.id)[:cash_balance], account.currency)
    def holdings(account) = @values.fetch(account.id)[:holdings]
    def existed?(account) = @values.key?(account.id)
  end

  setup do
    @user = users(:family_admin)
    @user.update!(preferences: {})
    @settings = Zakat::Settings.new(@user)
    @valuation = ValuationStub.new(as_of: Date.current)
    @rules = Zakat::Madhhab::Hanafi::AccountRules.new(@settings, valuation: @valuation)
  end

  test "every rule has evidence and every needs_answer line has a question_key" do
    Zakat::Madhhab::Hanafi::AccountRules::RULES.each do |rule|
      assert rule[:evidence].present?, rule.inspect
      rule[:lines].select { |line| line[:treatment] == :needs_answer }.each do |line|
        assert line[:question_key].present?, rule.inspect
      end
    end
  end

  test "the last rule matches any account" do
    assert_equal [ :lines, :evidence ], Zakat::Madhhab::Hanafi::AccountRules::RULES.last.keys
  end

  test "the Hanafi rule set classifies through these rules" do
    account = create_account(Depository, subtype: "cash", balance: 500)

    assert_equal @rules.classify(account), Zakat::Madhhab.for("hanafi").classify(account, settings: @settings, valuation: @valuation)
  end

  test "amounts are the values on the zakat date, not today's balance" do
    account = create_account(Depository, subtype: "checking", balance: 30_000)
    account.unstub(:balance)
    account.update!(balance: 20_000)

    line = only_line(account)

    assert_equal 20_000, account.reload.balance
    assert_equal Money.new(30_000, "USD"), line.amount
  end

  test "no rule reads the account's current balance, cash or holdings" do
    accounts = [
      create_account(Depository, subtype: "checking", balance: 30_000),
      create_account(Depository, subtype: "savings", balance: 1000),
      create_account(Investment, subtype: "brokerage", balance: 9000, cash_balance: 1000),
      create_account(Investment, subtype: "ppf", balance: 5000, cash_balance: 0),
      create_account(Crypto, balance: 4000, cash_balance: 500),
      create_account(CreditCard, balance: 3000)
    ]
    create_holding(accounts[2], sub_class: "precious_metal", amount: 4000)
    create_holding(accounts[2], sub_class: "stock", amount: 4000)
    add_interest(accounts[1], 50)

    accounts.each do |account|
      assert_raises(Mocha::ExpectationError) { account.balance }
      assert_raises(Mocha::ExpectationError) { account.cash_balance }
      assert_raises(Mocha::ExpectationError) { account.current_holdings }
      assert @rules.classify(account).any?
    end
  end

  test "cash is zakatable at its balance" do
    line = only_line(create_account(Depository, subtype: "cash", balance: 5000))

    assert_equal :zakatable, line.treatment
    assert_equal Money.new(5000, "USD"), line.amount
    assert_equal "Account types: Depository cash", line.evidence
  end

  test "a deposit at an Islamic bank is zakatable in full, profit included" do
    with_islamic_bank do
      [ "checking", "savings", "cd", "money_market", nil ].each do |subtype|
        account = create_account(Depository, subtype: subtype, balance: 10_000, institution_name: "Example Islamic Bank")
        add_interest(account, 400)

        line = only_line(account)

        assert_equal :zakatable, line.treatment
        assert_equal Money.new(10_000, "USD"), line.amount
        assert_equal :islamic_institution, line.reason
      end
    end
  end

  test "a conventional deposit without interest is zakatable in full" do
    [ "checking", "savings", "cd", "money_market", nil ].each do |subtype|
      line = only_line(create_account(Depository, subtype: subtype, balance: 1200))

      assert_equal :zakatable, line.treatment
      assert_equal Money.new(1200, "USD"), line.amount
      assert_equal :no_interest_detected, line.reason
    end
  end

  test "a conventional deposit splits interest out to purify" do
    account = create_account(Depository, subtype: "checking", balance: 30_000, institution_name: "Big Conventional Bank")
    add_interest(account, 300)

    zakatable, purify = @rules.classify(account)

    assert_equal [ :zakatable, Money.new(29_700, "USD"), :interest_removed ], [ zakatable.treatment, zakatable.amount, zakatable.reason ]
    assert_equal [ :purify, Money.new(300, "USD"), :conventional_interest ], [ purify.treatment, purify.amount, purify.reason ]
    assert_match "IIFA 10", purify.evidence
  end

  test "the zakatable part of a conventional deposit never goes below zero" do
    account = create_account(Depository, subtype: "savings", balance: 100)
    add_interest(account, 250)

    line = only_line(account)

    assert_equal :purify, line.treatment
    assert_equal Money.new(250, "USD"), line.amount
  end

  test "interest only counts up to the zakat date" do
    @valuation.as_of = Date.new(2026, 6, 1)
    account = create_account(Depository, subtype: "savings", balance: 1000)
    add_interest(account, 50, date: Date.new(2026, 7, 1))

    assert_equal [ :zakatable ], @rules.classify(account).map(&:treatment)
  end

  test "interest in a currency with no rate leaves the account waiting for an answer" do
    account = create_account(Depository, subtype: "savings", balance: 1000)
    add_interest(account, 50, currency: "EUR")

    line = only_line(account)

    assert_equal :needs_answer, line.treatment
    assert_equal :missing_exchange_rate, line.question_key
  end

  test "an hsa deposit needs an answer" do
    line = only_line(create_account(Depository, subtype: "hsa", balance: 1200))

    assert_equal :needs_answer, line.treatment
    assert_equal :hsa_ruling, line.question_key
  end

  test "a deposit subtype with no rule needs an answer about the bank" do
    account = create_account(Depository, subtype: "cash", balance: 10)
    account.stubs(:subtype).returns("unexpected")

    line = only_line(account)

    assert_equal :needs_answer, line.treatment
    assert_equal :bank_type, line.question_key
  end

  test "locked pensions are exempt until received" do
    Zakat::Madhhab::Hanafi::AccountRules::LOCKED_PENSION_SUBTYPES.each do |subtype|
      line = only_line(create_account(Investment, subtype: subtype, balance: 20_000, cash_balance: 0))

      assert_equal :exempt, line.treatment
      assert_equal :locked_until_received, line.reason
      assert_match "IslamQA 252545", line.evidence
    end
  end

  test "conventional life insurance is exempt and flagged as a haram product" do
    line = only_line(create_account(Investment, subtype: "life_insurance", balance: 9000, cash_balance: 0))

    assert_equal :exempt, line.treatment
    assert_equal :haram_product, line.reason
    assert_match "IIFA 9", line.evidence
  end

  test "interest-bearing schemes and bonds count the capital and purify the interest" do
    Zakat::Madhhab::Hanafi::AccountRules::INTEREST_SCHEME_SUBTYPES.each do |subtype|
      account = create_account(Investment, subtype: subtype, balance: 5000, cash_balance: 0)
      add_interest(account, 200)

      zakatable, purify = @rules.classify(account)

      assert_equal [ :zakatable, Money.new(4800, "USD") ], [ zakatable.treatment, zakatable.amount ], subtype
      assert_equal [ :purify, Money.new(200, "USD") ], [ purify.treatment, purify.amount ], subtype
      assert_match "IIFA 62", zakatable.evidence
    end
  end

  test "open rulings for investment subtypes need an answer" do
    cases = { "sgb" => :sgb_ruling, "hsa" => :hsa_ruling, "ugma" => :child_wealth, "utma" => :child_wealth }
    Zakat::Madhhab::Hanafi::AccountRules::RETIREMENT_PLAN_SUBTYPES.each { |subtype| cases[subtype] = :retirement_plan_ruling }

    cases.each do |subtype, question_key|
      line = only_line(create_account(Investment, subtype: subtype, balance: 1000, cash_balance: 100))

      assert_equal :needs_answer, line.treatment, subtype
      assert_equal question_key, line.question_key, subtype
    end
  end

  test "every listed investment subtype exists in Sure" do
    rules = Zakat::Madhhab::Hanafi::AccountRules
    listed = rules::LOCKED_PENSION_SUBTYPES + rules::INTEREST_SCHEME_SUBTYPES + rules::RETIREMENT_PLAN_SUBTYPES + rules::CHILD_SUBTYPES

    assert_empty listed - Investment::SUBTYPES.keys
  end

  test "rule 3: a gold investment account is zakatable at its balance" do
    line = only_line(create_account(Investment, subtype: "gold", balance: 3000, cash_balance: 0))

    assert_equal :zakatable, line.treatment
    assert_equal Money.new(3000, "USD"), line.amount
  end

  test "rule 4: other investments split into cash, precious metal and the rest" do
    account = create_account(Investment, subtype: "brokerage", balance: 10_000, cash_balance: 1000)
    create_holding(account, sub_class: "precious_metal", amount: 4000)
    create_holding(account, sub_class: "stock", amount: 3000)
    create_holding(account, sub_class: "etf", amount: 2000)

    lines = @rules.classify(account)

    assert_equal [ :zakatable, :zakatable, :needs_answer ], lines.map(&:treatment)
    assert_equal [ 1000, 4000, 5000 ], lines.map { |line| line.amount.amount }
    assert_equal :holding_intent, lines.last.question_key
    assert_equal 1, lines.map(&:evidence).uniq.size
    assert_equal 3, lines.map(&:label).uniq.size
  end

  test "rule 4: parts with a zero amount are left out" do
    account = create_account(Investment, subtype: "brokerage", balance: 2000, cash_balance: 0)
    create_holding(account, sub_class: "stock", amount: 2000)

    lines = @rules.classify(account)

    assert_equal [ :needs_answer ], lines.map(&:treatment)
    assert_equal Money.new(2000, "USD"), lines.first.amount
  end

  test "rule 4: a holding with no exchange rate needs an answer instead of counting" do
    account = create_account(Investment, subtype: "brokerage", balance: 5000, cash_balance: 0)
    gold = create_holding(account, sub_class: "precious_metal", amount: 3000)
    foreign = create_holding(account, sub_class: "precious_metal", amount: 100, currency: "EUR")

    lines = @rules.classify(account)
    missing = lines.find { |line| line.reason == :missing_exchange_rate }

    assert_equal Money.new(3000, "USD"), lines.first.amount
    assert_equal :needs_answer, missing.treatment
    assert_equal :missing_exchange_rate, missing.question_key
    assert_equal Money.new(100, "EUR"), missing.amount
    assert_equal foreign.security, missing.security
  end

  test "rule 4: a holding in another currency is converted to the account currency" do
    account = create_account(Investment, subtype: "brokerage", balance: 5000, cash_balance: 0)
    foreign = create_holding(account, sub_class: "precious_metal", amount: 100, currency: "EUR")
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: @valuation.as_of, rate: 1.2)

    assert_equal Money.new(120, "USD"), @rules.classify(account).first.amount
  end

  test "rule 5: crypto counts cash and asks about the holdings" do
    account = create_account(Crypto, balance: 6000, cash_balance: 500)
    create_holding(account, sub_class: "cryptocurrency", amount: 5500)

    lines = @rules.classify(account)

    assert_equal [ :zakatable, :needs_answer ], lines.map(&:treatment)
    assert_equal [ 500, 5500 ], lines.map { |line| line.amount.amount }
    assert_equal :crypto_ruling, lines.last.question_key
  end

  test "rule 5: a crypto wallet without holdings records still shows its value" do
    account = create_account(Crypto, balance: 4000, cash_balance: 0)

    line = only_line(account)

    assert_equal :needs_answer, line.treatment
    assert_equal Money.new(4000, "USD"), line.amount
  end

  test "rule 6: an other asset answered as gold or silver is zakatable" do
    %w[gold silver].each do |metal|
      account = create_account(OtherAsset, balance: 8000)
      @settings.answer!(:other_asset_kind, account: account, value: metal)

      assert_equal :zakatable, only_line(account).treatment
    end
  end

  test "rule 6: an other asset marked gold or silver is zakatable" do
    %w[gold silver].each do |metal|
      account = create_account(OtherAsset, balance: 8000)
      @settings.update!(accounts: { account.id => { metal: metal } })

      line = only_line(account)

      assert_equal :zakatable, line.treatment
      assert_equal Money.new(8000, "USD"), line.amount
    end
  end

  test "rule 7: an unmarked other asset needs an answer" do
    line = only_line(create_account(OtherAsset, balance: 8000))

    assert_equal :needs_answer, line.treatment
    assert_equal :other_asset_kind, line.question_key
  end

  test "rules 8 and 9: property and vehicles are exempt as personal use" do
    [ Property, Vehicle ].each do |type|
      line = only_line(create_account(type, balance: 40_000))

      assert_equal :exempt, line.treatment
      assert_equal :assumed_personal_use, line.reason
      assert_match "Bukhari 1464", line.evidence
    end
  end

  test "rules 10 and 11: credit cards and other liabilities are deductible at the positive balance" do
    [ CreditCard, OtherLiability ].each do |type|
      line = only_line(create_account(type, balance: 3000))

      assert_equal :deductible, line.treatment
      assert_equal Money.new(3000, "USD"), line.amount
      assert line.amount.positive?
    end
  end

  test "rule 12: loans need an answer" do
    line = only_line(create_account(Loan, balance: 100_000))

    assert_equal :needs_answer, line.treatment
    assert_equal :loan_deduction, line.question_key
  end

  test "rule 13: an account type with no rule needs an answer" do
    account = create_account(Depository, subtype: "cash", balance: 10)
    account.stubs(:accountable_type).returns("Unknown")

    line = only_line(account)

    assert_equal :needs_answer, line.treatment
    assert_equal :unknown_account_type, line.question_key
  end

  test "the first matching rule wins" do
    account = create_account(OtherAsset, balance: 500)
    @settings.update!(accounts: { account.id => { metal: "gold" } })

    assert_equal :zakatable, only_line(account).treatment
  end

  test "phase 2 end-to-end lines" do
    with_islamic_bank do
      checking = create_account(Depository, subtype: "checking", balance: 30_000, institution_name: "Conventional Bank")
      add_interest(checking, 300)
      islamic = create_account(Depository, subtype: "savings", balance: 10_000, institution_name: "Example Islamic Bank")
      pension = create_account(Investment, subtype: "pension", balance: 20_000, cash_balance: 0)

      assert_equal [ [ :zakatable, 29_700 ], [ :purify, 300 ] ], @rules.classify(checking).map { |l| [ l.treatment, l.amount.amount ] }
      assert_equal [ [ :zakatable, 10_000 ] ], @rules.classify(islamic).map { |l| [ l.treatment, l.amount.amount ] }
      assert_equal [ [ :exempt, :locked_until_received ] ], @rules.classify(pension).map { |l| [ l.treatment, l.reason ] }
    end
  end

  test "phase 1 end-to-end lines" do
    wallet = create_account(Depository, subtype: "cash", balance: 5000)
    checking = create_account(Depository, subtype: "checking", balance: 30_000)
    car = create_account(Vehicle, balance: 15_000)
    visa = create_account(CreditCard, balance: 3000)

    assert_equal [ :zakatable, 5000 ], [ only_line(wallet).treatment, only_line(wallet).amount.amount ]
    assert_equal [ :zakatable, 30_000 ], [ only_line(checking).treatment, only_line(checking).amount.amount ]
    assert_equal [ :exempt, :assumed_personal_use ], [ only_line(car).treatment, only_line(car).reason ]
    assert_equal [ :deductible, 3000 ], [ only_line(visa).treatment, only_line(visa).amount.amount ]
  end

  test "lines in the account currency are not converted" do
    line = only_line(create_account(Depository, subtype: "checking", balance: 900, currency: "ILS"))

    assert_equal Money.new(900, "ILS"), line.amount
  end

  test "accounts excluded from reports are still counted, with a reason" do
    account = create_account(Depository, subtype: "checking", balance: 700, exclude_from_reports: true)

    line = only_line(account)

    assert_equal :zakatable, line.treatment
    assert_equal :excluded_from_reports, line.reason
  end

  test "an excluded account keeps a reason a rule already gave" do
    line = only_line(create_account(Vehicle, balance: 700, exclude_from_reports: true))

    assert_equal :assumed_personal_use, line.reason
  end

  private
    def only_line(account)
      lines = @rules.classify(account)
      assert_equal 1, lines.size, lines.inspect
      lines.first
    end

    def create_account(type, balance:, subtype: nil, cash_balance: nil, currency: "USD", exclude_from_reports: false, institution_name: nil)
      accountable = type.new
      accountable.subtype = subtype if subtype
      attrs = {
        family: @user.family, owner: @user, name: "#{type.name} #{SecureRandom.hex(3)}",
        balance: balance, currency: currency, accountable: accountable, exclude_from_reports: exclude_from_reports,
        institution_name: institution_name
      }
      attrs[:cash_balance] = cash_balance if cash_balance
      account = Account.create!(attrs)
      @valuation.set(account, balance: balance, cash_balance: cash_balance || 0)
      guard_current_values(account)
      account
    end

    # Rules must read @valuation only; any call to these fails the test.
    def guard_current_values(account)
      %i[balance cash_balance current_holdings].each do |method|
        account.stubs(method).raises(Mocha::ExpectationError, "rules read account.#{method}")
      end
    end

    def add_interest(account, amount, date: Date.current - 1.day, currency: account.currency)
      account.entries.create!(
        date: date, name: "Interest", amount: -amount, currency: currency,
        entryable: Transaction.new(investment_activity_label: "Interest")
      )
    end

    def with_islamic_bank
      Zakat::IslamicInstitutions.stubs(:entries).returns([
        { "name" => "Example Islamic Bank", "aliases" => [], "domains" => [ "example-islamic.test" ], "country" => "PS", "sources" => [ "https://example-islamic.test" ] }
      ])
      yield
    end

    def create_holding(account, sub_class:, amount:, currency: account.currency)
      security = Security.create!(ticker: "Z#{SecureRandom.hex(3).upcase}", name: "#{sub_class} security", asset_sub_class: sub_class)
      holding = Holding.create!(account: account, security: security, date: @valuation.as_of, qty: 1, price: amount, amount: amount, currency: currency)
      @valuation.add_holding(account, holding)
      holding
    end
end
