require "test_helper"

# Most tests stand in the settings, rules and payments to test the
# orchestration alone; the end-to-end test uses the real ones.
class Zakat::CalculatorTest < ActiveSupport::TestCase
  include BalanceTestHelper

  class FakeRules
    def initialize(lines_by_account = nil, deduct_debts: true, **lines_by_id)
      @lines_by_account = lines_by_account || lines_by_id
      @deduct_debts = deduct_debts
    end

    def classify(account, settings:)
      @lines_by_account.fetch(account.id, []).map do |treatment, amount, question_key|
        Zakat::Line.new(
          account: account, label: account.name, treatment: treatment,
          amount: amount && Money.new(amount, account.currency),
          reason: nil, question_key: question_key, evidence: "test"
        )
      end
    end

    def deduct_debts? = @deduct_debts
    def hawl_checker = Zakat::Madhhab::Hanafi::Hawl
  end

  setup do
    ExchangeRate.stubs(:provider).returns(nil)
    @family = families(:empty)
    @family.update!(currency: "ILS")
    @user = users(:empty)
    @zakat_date = Date.new(2026, 6, 1)
    @start_date = @zakat_date - Zakat::Config.lunar_year_days
    [ @start_date, @zakat_date ].each do |date|
      ExchangeRate.create!(from_currency: "XAU", to_currency: "ILS", rate: BigDecimal("9331.05"), date: date)
      ExchangeRate.create!(from_currency: "XAG", to_currency: "ILS", rate: BigDecimal("108.86225"), date: date)
    end
    @payments = stub(paid_between: Money.new(0, "ILS"))
  end

  test "disabled returns immediately without touching accounts" do
    Zakat::Madhhab.expects(:for).never

    result = calculator(settings: settings(enabled?: false)).result

    assert_equal :disabled, result.status
    assert_empty result.lines
  end

  test "missing nisab basis or zakat date is missing settings" do
    assert_equal :missing_settings, calculator(settings: settings(nisab_basis: nil)).result.status
    assert_equal :missing_settings, calculator(settings: settings(zakat_date: nil)).result.status
  end

  test "end to end: 1,000 due and 800 remaining after a 200 payment" do
    wallet = account!("Wallet", Depository.new(subtype: "cash"))
    bank = account!("Bank", Depository.new(subtype: "checking"))
    gold = account!("Gold jewellery", OtherAsset.new)
    savings = account!("Savings", Depository.new(subtype: "savings"))
    car = account!("Car", Vehicle.new)
    visa = account!("Visa", CreditCard.new)
    other_user = users(:sure_support_staff)
    shared = @family.accounts.create!(name: "Shared", accountable: Depository.new, currency: "ILS", balance: 99_000, owner: other_user)
    AccountShare.create!(account: shared, user: @user, permission: "full_control", include_in_finances: true)

    { wallet => 5_000, bank => 30_000, gold => 8_000, visa => 3_000 }.each do |account, amount|
      create_balance(account: account, date: @zakat_date, balance: amount)
    end
    create_balance(account: bank, date: @start_date, balance: 30_000)
    create_balance(account: shared, date: @start_date, balance: 99_000)

    rules = FakeRules.new(
      wallet.id => [ [ :zakatable, 5_000 ] ],
      bank.id => [ [ :zakatable, 30_000 ] ],
      gold.id => [ [ :zakatable, 8_000 ] ],
      savings.id => [ [ :needs_answer, nil, :islamic_or_conventional ] ],
      car.id => [ [ :exempt, nil ] ],
      visa.id => [ [ :deductible, 3_000 ] ],
      shared.id => [ [ :zakatable, 99_000 ] ]
    )
    Zakat::Madhhab.stubs(:for).with("hanafi").returns(rules)
    payments = mock
    payments.expects(:paid_between).with(@start_date, @zakat_date).returns(Money.new(200, "ILS"))

    result = calculator(payments: payments).result

    assert_equal :due, result.status
    assert_equal "hanafi", result.madhhab
    assert_equal Money.new(25_500, "ILS"), result.nisab
    assert_equal Money.new(40_000, "ILS"), result.net
    assert_equal Money.new(1_000, "ILS"), result.zakat_due
    assert_equal Money.new(200, "ILS"), result.already_paid
    assert_equal Money.new(800, "ILS"), result.remaining
    assert_equal @start_date, result.start_date
    assert_equal Money.new(30_000, "ILS"), result.hawl_detail[:net_at_start]
    assert_equal Money.new(300, "ILS"), result.nisab_detail[:gold_per_gram]
    assert_not_includes result.lines.map { |row| row.line.account }, shared
    assert_equal 6, result.lines.size
  end

  test "a line without an exchange rate needs an answer and is never zero" do
    bank = account!("Bank", Depository.new)
    dollars = account!("Dollars", Depository.new, currency: "USD")
    create_balance(account: bank, date: @start_date, balance: 30_000)
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(bank.id => [ [ :zakatable, 30_000 ] ], dollars.id => [ [ :zakatable, 1_000 ] ]))

    result = calculator.result
    row = result.lines.find { |r| r.line.account == dollars }

    assert_equal :needs_answer, row.line.treatment
    assert_equal :missing_exchange_rate, row.line.reason
    assert_equal :missing_exchange_rate, row.line.question_key
    assert_nil row.converted_amount
    assert_equal Money.new(1_000, "USD"), row.line.amount
    assert_equal Money.new(30_000, "ILS"), result.net
    assert_equal :due, result.status
  end

  test "debts are not deducted when the rule set says so" do
    bank = account!("Bank", Depository.new)
    visa = account!("Visa", CreditCard.new)
    create_balance(account: bank, date: @start_date, balance: 30_000)
    create_balance(account: visa, date: @start_date, balance: 3_000)
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new({ bank.id => [ [ :zakatable, 30_000 ] ], visa.id => [ [ :deductible, 3_000 ] ] }, deduct_debts: false))

    result = calculator.result

    assert_equal Money.new(30_000, "ILS"), result.net
    assert_equal Money.new(750, "ILS"), result.zakat_due
  end

  test "hawl not complete is not due with the hawl reason" do
    bank = account!("Bank", Depository.new)
    create_balance(account: bank, date: @start_date, balance: 10_000)
    create_balance(account: bank, date: @zakat_date, balance: 30_000)
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(bank.id => [ [ :zakatable, 30_000 ] ]))

    result = calculator.result

    assert_equal :not_due, result.status
    assert_equal :below_nisab_at_start, result.reason
    assert_nil result.zakat_due
    assert_equal Money.new(10_000, "ILS"), result.hawl_detail[:net_at_start]
  end

  test "no gold price is missing prices" do
    ExchangeRate.where(from_currency: "XAU").delete_all
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new({}))

    result = calculator.result

    assert_equal :missing_prices, result.status
    assert_equal :missing, result.nisab_detail[:source]
  end

  test "paid more than due leaves nothing remaining" do
    bank = account!("Bank", Depository.new)
    create_balance(account: bank, date: @start_date, balance: 30_000)
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(bank.id => [ [ :zakatable, 30_000 ] ]))

    result = calculator(payments: stub(paid_between: Money.new(5_000, "ILS"))).result

    assert_equal Money.new(0, "ILS"), result.remaining
  end

  test "end to end with the real settings, Hanafi rules and payments" do
    wallet = account!("Wallet", Depository.new(subtype: "cash"), balance: 5_000)
    bank = account!("Bank", Depository.new(subtype: "checking"), balance: 30_000)
    gold = account!("Gold jewellery", OtherAsset.new, balance: 8_000)
    account!("Savings", Depository.new(subtype: "savings"), balance: 10_000)
    account!("Car", Vehicle.new, balance: 40_000)
    visa = account!("Visa", CreditCard.new, balance: 3_000)
    shared = @family.accounts.create!(name: "Shared", accountable: Depository.new(subtype: "checking"), currency: "ILS",
      balance: 99_000, owner: users(:sure_support_staff))
    AccountShare.create!(account: shared, user: @user, permission: "full_control", include_in_finances: true)

    create_balance(account: bank, date: @start_date, balance: 30_000)
    { wallet => 5_000, bank => 30_000, gold => 8_000, visa => 3_000 }.each do |account, amount|
      create_balance(account: account, date: @zakat_date, balance: amount)
    end

    Zakat::Settings.new(@user).update!(
      enabled: true, madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: @zakat_date,
      accounts: { gold.id => { metal: "gold" } }
    )
    Zakat::Payments.new(user: @user, family: @family).record!(account: bank, amount: 200, date: @zakat_date)

    result = Zakat::Calculator.new(user: @user.reload, family: @family).result

    assert_equal :due, result.status
    assert_equal Money.new(25_500, "ILS"), result.nisab
    assert_equal Money.new(40_000, "ILS"), result.net
    assert_equal Money.new(1_000, "ILS"), result.zakat_due
    assert_equal Money.new(200, "ILS"), result.already_paid
    assert_equal Money.new(800, "ILS"), result.remaining
    assert_not_includes result.lines.map { |row| row.line.account }, shared
    treatments = result.lines.to_h { |row| [ row.line.account.name, row.line.treatment ] }
    assert_equal({ "Bank" => :zakatable, "Car" => :exempt, "Gold jewellery" => :zakatable,
                   "Savings" => :needs_answer, "Visa" => :deductible, "Wallet" => :zakatable }, treatments)
  end

  test "a payment without an exchange rate is missing prices, never zero" do
    bank = account!("Bank", Depository.new(subtype: "checking"))
    create_balance(account: bank, date: @start_date, balance: 30_000)
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(bank.id => [ [ :zakatable, 30_000 ] ]))
    payments = stub
    payments.stubs(:paid_between).raises(Money::ConversionError.new(from_currency: "USD", to_currency: "ILS", date: @zakat_date))

    result = calculator(payments: payments).result

    assert_equal :missing_prices, result.status
    assert_equal :missing_exchange_rate, result.reason
  end

  private
    def settings(**overrides)
      stub({ enabled?: true, madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: @zakat_date }.merge(overrides))
    end

    def calculator(settings: settings(), payments: @payments)
      Zakat::Calculator.new(user: @user, family: @family, settings: settings, payments: payments)
    end

    def account!(name, accountable, currency: "ILS", balance: 0)
      @family.accounts.create!(name: name, accountable: accountable, currency: currency, balance: balance, owner: @user)
    end
end
