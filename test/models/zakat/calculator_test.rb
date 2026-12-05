require "test_helper"

# Most tests stand in the rules (and settings/payments) to test the
# orchestration alone; the E1, E2 and E3 end-to-end tests use the real ones.
class Zakat::CalculatorTest < ActiveSupport::TestCase
  include BalanceTestHelper

  class FakeRules
    def initialize(lines_by_account = nil, deduct_debts: true, **lines_by_id)
      @lines_by_account = lines_by_account || lines_by_id
      @deduct_debts = deduct_debts
    end

    # amount :balance stands for the account value on the zakat date.
    def classify(account, settings:, valuation:)
      @lines_by_account.fetch(account.id, []).map do |treatment, amount, question_key|
        amount = valuation.balance(account).amount if amount == :balance
        Zakat::Line.new(
          account: account, label: account.name, treatment: treatment,
          amount: amount && Money.new(amount, account.currency),
          reason: nil, question_key: question_key, evidence: "test"
        )
      end
    end

    def deduct_debts? = @deduct_debts
    def questions(account, settings:, valuation:) = []
    def relevant_question_keys = []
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

  test "E1 end to end: 1,050 due, then 1,055 due and 855 remaining after a 200 payment" do
    wallet = account!("Wallet", Depository.new(subtype: "cash"), balance: 5_000)
    bank = account!("Checking", Depository.new(subtype: "checking"), balance: 30_000)
    savings = account!("Savings", Depository.new(subtype: "savings"), balance: 10_000)
    car = account!("Car", Vehicle.new, balance: 40_000)
    visa = account!("Visa", CreditCard.new, balance: 3_000)
    shared = @family.accounts.create!(name: "Shared", accountable: Depository.new(subtype: "checking"), currency: "ILS",
      balance: 99_000, owner: users(:sure_support_staff))
    AccountShare.create!(account: shared, user: @user, permission: "full_control", include_in_finances: true)
    Zakat::Ownership.new(user: users(:sure_support_staff), family: @family).confirm_split!(shared, {})

    create_balance(account: bank, date: @start_date, balance: 30_000)
    { wallet => 5_000, bank => 30_000, savings => 10_000, car => 40_000, visa => 3_000, shared => 99_000 }.each do |account, amount|
      create_balance(account: account, date: @zakat_date, balance: amount)
    end
    Zakat::Settings.new(@user).update!(enabled: true, madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: @zakat_date)
    Zakat::Settings.new(@user).answer!(:hold_to_sell, account: car, value: "no")

    result = Zakat::Calculator.new(user: @user.reload, family: @family).result

    assert_equal :due, result.status
    assert_equal Money.new(85_000, "ILS"), result.gross_assets
    assert_equal Money.new(45_000, "ILS"), result.zakatable_total
    assert_equal Money.new(3_000, "ILS"), result.deductible_total
    assert_equal Money.new(0, "ILS"), result.add_back
    assert_equal Money.new(25_500, "ILS"), result.nisab
    assert_equal Money.new(42_000, "ILS"), result.net
    assert_equal Money.new(1_050, "ILS"), result.zakat_due
    assert_not_includes result.lines.map { |row| row.line.account }, shared
    treatments = result.lines.to_h { |row| [ row.line.account.name, row.line.treatment ] }
    assert_equal({ "Car" => :exempt, "Checking" => :zakatable, "Savings" => :zakatable,
                   "Visa" => :deductible, "Wallet" => :zakatable }, treatments)

    Zakat::Payments.new(user: @user, family: @family).record!(account: bank, amount: 200, date: @zakat_date - 30)
    result = Zakat::Calculator.new(user: @user, family: @family).result

    assert_equal Money.new(200, "ILS"), result.add_back
    assert_equal Money.new(42_200, "ILS"), result.net
    assert_equal Money.new(1_055, "ILS"), result.zakat_due
    assert_equal Money.new(200, "ILS"), result.already_paid
    assert_equal Money.new(855, "ILS"), result.remaining
  end

  test "E2 end to end: each owner pays on their own share and interest is purified, not zakat" do
    wife = users(:sure_support_staff)
    Zakat::IslamicInstitutions.stubs(:entries).returns([ { "name" => "Example Islamic Bank", "aliases" => [], "domains" => [] } ])
    wallet = account!("Wallet", Depository.new(subtype: "cash"), balance: 30_000)
    joint = account!("Joint savings", Depository.new(subtype: "savings"), balance: 20_000)
    islamic = account!("Islamic savings", Depository.new(subtype: "savings"), balance: 10_000, institution_name: "Example Islamic Bank")
    pension = account!("Pension", Investment.new(subtype: "pension"), balance: 20_000)
    AccountShare.create!(account: joint, user: wife, permission: "full_control", include_in_finances: true)
    Zakat::Ownership.new(user: @user, family: @family).confirm_split!(joint, wife.id => 50)
    joint.entries.create!(date: @start_date + 30, name: "Interest", amount: -600, currency: "ILS",
      entryable: Transaction.new(investment_activity_label: "Interest"))
    islamic.entries.create!(date: @start_date + 30, name: "Profit", amount: -250, currency: "ILS", entryable: Transaction.new)
    { wallet => 30_000, joint => 20_000, islamic => 10_000, pension => 20_000 }.each do |account, amount|
      create_balance(account: account, date: @start_date, balance: amount)
      create_balance(account: account, date: @zakat_date, balance: amount)
    end
    [ @user, wife ].each do |user|
      Zakat::Settings.new(user).update!(enabled: true, madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: @zakat_date)
    end

    result = Zakat::Calculator.new(user: @user.reload, family: @family).result

    assert_equal :due, result.status
    assert_equal Money.new(49_700, "ILS"), result.net
    assert_equal Money.new(BigDecimal("1242.5"), "ILS"), result.zakat_due
    assert_equal Money.new(300, "ILS"), result.purify_total
    assert_equal BigDecimal(50), result.ownership[joint.id]
    assert_equal Money.new(9_700, "ILS"), converted(result, joint, :zakatable)
    assert_equal Money.new(300, "ILS"), converted(result, joint, :purify)
    assert_equal Money.new(10_000, "ILS"), converted(result, islamic, :zakatable)
    assert_equal [ :exempt ], result.lines.select { |row| row.line.account == pension }.map { |row| row.line.treatment }
    assert_equal Money.new(49_700, "ILS"), result.hawl_detail[:net_at_end]

    wife_result = Zakat::Calculator.new(user: wife.reload, family: @family).result
    assert_equal [ joint ], wife_result.lines.map { |row| row.line.account }.uniq
    assert_equal Money.new(9_700, "ILS"), wife_result.zakatable_total
    assert_equal Money.new(300, "ILS"), wife_result.purify_total

    joint.account_shares.destroy_all
    result = Zakat::Calculator.new(user: @user, family: @family).result
    assert_equal BigDecimal(100), result.ownership[joint.id]
    assert_equal Money.new(59_400, "ILS"), result.zakatable_total
    assert_equal Money.new(600, "ILS"), result.purify_total
  end

  test "E3 end to end: the full worked example" do
    example = worked_example!
    shares, brokerage, car_loan = example.values_at(:shares, :brokerage, :car_loan)

    result = Zakat::Calculator.new(user: @user.reload, family: @family).result

    assert_equal :due, result.status
    assert_equal Money.new(540_000, "ILS"), result.gross_assets
    assert_equal Money.new(68_700, "ILS"), result.zakatable_total
    assert_equal Money.new(500, "ILS"), result.add_back
    assert_equal Money.new(3_000, "ILS"), result.deductible_total
    assert_equal Money.new(66_200, "ILS"), result.net
    assert_equal Money.new(25_500, "ILS"), result.nisab
    assert_equal Money.new(1_655, "ILS"), result.zakat_due
    assert_equal Money.new(1_155, "ILS"), result.remaining
    assert_equal Money.new(300, "ILS"), result.purify_total

    treatments = result.lines.map { |row| [ row.line.account.name, row.line.treatment, row.line.reason ] }
    assert_includes treatments, [ "Pension", :exempt, :locked_until_received ]
    %w[House Car Watch].each { |name| assert_includes treatments, [ name, :exempt, :personal_use ] }
    shares_row = result.lines.find { |row| row.line.security == shares }
    assert_equal [ :needs_answer, :share_intent ], [ shares_row.line.treatment, shares_row.line.question_key ]
    loan_row = result.lines.find { |row| row.line.account == car_loan }
    assert_equal [ :needs_answer, :loan_deduction ], [ loan_row.line.treatment, loan_row.line.question_key ]

    assert_equal [ [ :share_intent, brokerage, shares ] ],
      result.pending_questions.map { |question| [ question.key, question.account, question.security ] }
    assert_equal "silver_595g", result.alternative.nisab_detail[:basis]
    assert_equal :due, result.alternative.status
    assert_equal Money.new(1_655, "ILS"), result.alternative.zakat_due
  end

  test "Phase 4 end to end: a shared zakatable account waits for its split" do
    example = worked_example!
    wife, islamic, house = example.values_at(:wife, :islamic, :house)
    Zakat::Settings.new(wife).update!(enabled: true, madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: @zakat_date)
    [ islamic, house ].each do |account|
      AccountShare.create!(account: account, user: wife, permission: "full_control", include_in_finances: true)
    end

    review = Zakat::Questions.new(user: @user.reload, family: @family,
      accounts: Zakat::Ownership.new(user: @user, family: @family).accounts).review
    assert_equal "no", review.find { |question| question.key == :hold_to_sell && question.account == house }.answer

    result = Zakat::Calculator.new(user: @user, family: @family).result
    assert_equal :needs_ownership, result.status
    assert_equal [ islamic ], result.ownership_needed
    assert result.lines.any?
    assert_nil result.net
    assert_nil result.zakat_due

    wife_result = Zakat::Calculator.new(user: wife.reload, family: @family).result
    assert_equal :waiting_for_owner, wife_result.status
    assert_equal [ islamic ], wife_result.waiting_on
    assert_nil wife_result.zakat_due

    Zakat::Ownership.new(user: @user, family: @family).confirm_split!(islamic, wife.id => 50)
    result = Zakat::Calculator.new(user: @user.reload, family: @family).result
    assert_equal :due, result.status
    assert_empty result.ownership_needed
    assert_equal Money.new(63_700, "ILS"), result.zakatable_total
    assert_equal Money.new(61_200, "ILS"), result.net
    assert_equal Money.new(1_530, "ILS"), result.zakat_due
    assert_equal :not_due, Zakat::Calculator.new(user: wife.reload, family: @family).result.status

    AccountShare.create!(account: islamic, user: users(:josh), permission: "read_only", include_in_finances: true)
    result = Zakat::Calculator.new(user: @user.reload, family: @family).result
    assert_equal :needs_ownership, result.status
    assert_equal [ islamic ], result.ownership_needed
  end

  test "30,000 on the zakat date and 20,000 today is zakat on 30,000, on the day and two months later" do
    bank = account!("Bank", Depository.new(subtype: "checking"), balance: 20_000)
    create_balance(account: bank, date: @start_date, balance: 30_000)
    create_balance(account: bank, date: @zakat_date, balance: 30_000)
    create_balance(account: bank, date: @zakat_date + 60, balance: 20_000)
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(bank.id => [ [ :zakatable, :balance ] ]))

    [ @zakat_date, @zakat_date + 60 ].each do |today|
      travel_to(today) do
        result = calculator.result

        assert_equal Money.new(30_000, "ILS"), result.lines.sole.converted_amount, "line on #{today}"
        assert_equal Money.new(30_000, "ILS"), result.gross_assets, "gross assets on #{today}"
        assert_equal Money.new(30_000, "ILS"), result.hawl_detail[:net_at_end], "hawl end on #{today}"
        assert_equal Money.new(750, "ILS"), result.zakat_due
      end
    end
  end

  test "an account disabled after the zakat date counts; one opened after it or deleted does not" do
    disabled = account!("Disabled later", Depository.new(subtype: "checking"))
    opened_later = account!("Opened later", Depository.new(subtype: "checking"))
    deleted = account!("Deleted", Depository.new(subtype: "checking"))
    create_balance(account: disabled, date: @start_date, balance: 30_000)
    create_balance(account: opened_later, date: @zakat_date + 1, balance: 50_000)
    create_balance(account: deleted, date: @start_date, balance: 40_000)
    disabled.update_columns(status: "disabled")
    deleted.update_columns(status: "pending_deletion")
    lines = [ disabled, opened_later, deleted ].to_h { |account| [ account.id, [ [ :zakatable, :balance ] ] ] }
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(lines))

    result = calculator.result

    assert_equal [ disabled ], result.lines.map { |row| row.line.account }
    assert_equal Money.new(30_000, "ILS"), result.net
    assert_equal Money.new(30_000, "ILS"), result.gross_assets
  end

  test "the alternative is the same net under the other nisab basis" do
    bank = account!("Bank", Depository.new(subtype: "checking"))
    create_balance(account: bank, date: @start_date, balance: 10_000)
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(bank.id => [ [ :zakatable, 10_000 ] ]))

    result = calculator.result

    assert_equal :not_due, result.status
    assert_equal :below_nisab_at_start, result.reason
    alternative = result.alternative
    assert_equal "silver_595g", alternative.nisab_detail[:basis]
    assert_equal :due, alternative.status
    assert_equal Money.new(BigDecimal("2082.5"), "ILS"), alternative.nisab
    assert_equal Money.new(10_000, "ILS"), alternative.net
    assert_equal Money.new(250, "ILS"), alternative.zakat_due
    assert_equal Money.new(10_000, "ILS"), alternative.hawl_detail[:net_at_start]
    assert_nil alternative.alternative

    silver = calculator(settings: settings(nisab_basis: "silver_595g")).result
    assert_equal :due, silver.status
    assert_equal "gold_85g", silver.alternative.nisab_detail[:basis]
    assert_equal :not_due, silver.alternative.status
  end

  test "under lower of two the alternative is the higher metal, and it is missing prices without one" do
    bank = account!("Bank", Depository.new(subtype: "checking"))
    create_balance(account: bank, date: @start_date, balance: 30_000)
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(bank.id => [ [ :zakatable, 30_000 ] ]))

    result = calculator(settings: settings(nisab_basis: "lower_of_two")).result

    assert_equal Money.new(BigDecimal("2082.5"), "ILS"), result.nisab
    assert_equal "gold_85g", result.alternative.nisab_detail[:basis]
    assert_equal :due, result.alternative.status

    ExchangeRate.where(from_currency: "XAG").delete_all
    gold = calculator.result
    assert_equal :due, gold.status
    assert_equal :missing_prices, gold.alternative.status
    assert_nil gold.alternative.zakat_due
  end

  test "a value older than stale_value_days is flagged and still counted" do
    bank = account!("Bank", Depository.new(subtype: "checking"))
    gold = account!("Gold bar", OtherAsset.new)
    create_balance(account: bank, date: @start_date, balance: 30_000)
    create_balance(account: gold, date: @start_date, balance: 5_000)
    gold.entries.create!(date: @zakat_date - Zakat::Config.stale_value_days - 1, name: "Value", amount: 5_000, currency: "ILS",
      entryable: Valuation.new(kind: "reconciliation"))
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(bank.id => [ [ :zakatable, 30_000 ] ], gold.id => [ [ :zakatable, 5_000 ] ]))

    result = calculator.result
    bank_row = result.lines.find { |row| row.line.account == bank }
    gold_row = result.lines.find { |row| row.line.account == gold }

    assert_nil bank_row.value_date
    assert_not bank_row.stale_value
    assert_equal @zakat_date - Zakat::Config.stale_value_days - 1, gold_row.value_date
    assert gold_row.stale_value
    assert_equal Money.new(35_000, "ILS"), result.zakatable_total

    gold.entries.create!(date: @zakat_date - 10, name: "Value", amount: 5_000, currency: "ILS", entryable: Valuation.new(kind: "reconciliation"))
    assert_not calculator.result.lines.find { |row| row.line.account == gold }.stale_value
  end

  test "a line without an exchange rate needs an answer and is never zero" do
    bank = account!("Bank", Depository.new)
    dollars = account!("Dollars", Depository.new, currency: "USD")
    create_balance(account: bank, date: @start_date, balance: 30_000)
    create_balance(account: dollars, date: @start_date, balance: 1_000)
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(bank.id => [ [ :zakatable, 30_000 ] ], dollars.id => [ [ :zakatable, 1_000 ] ]))

    result = calculator.result
    row = result.lines.find { |r| r.line.account == dollars }

    assert_equal :needs_answer, row.line.treatment
    assert_equal :missing_exchange_rate, row.line.reason
    assert_nil row.converted_amount
    assert_equal Money.new(1_000, "USD"), row.line.amount
    assert_equal Money.new(30_000, "ILS"), result.net
    assert_nil result.gross_assets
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

  test "a shared zakatable account without a confirmed split shows the lines and no figures" do
    bank = account!("Joint", Depository.new(subtype: "checking"))
    AccountShare.create!(account: bank, user: users(:sure_support_staff), permission: "full_control", include_in_finances: true)
    [ @start_date, @zakat_date ].each { |date| create_balance(account: bank, date: date, balance: 30_000) }
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(bank.id => [ [ :zakatable, :balance ] ]))

    result = calculator.result

    assert_equal :needs_ownership, result.status
    assert_equal [ bank ], result.ownership_needed
    assert_equal [ bank ], result.lines.map { |row| row.line.account }
    assert_nil result.net
    assert_nil result.zakat_due
    assert_nil result.remaining

    Zakat::Ownership.new(user: @user, family: @family).confirm_split!(bank, {})
    result = calculator.result

    assert_equal :due, result.status
    assert_equal BigDecimal(100), result.ownership[bank.id]
    assert_equal Money.new(30_000, "ILS"), result.net
    assert_equal Money.new(750, "ILS"), result.zakat_due
  end

  test "a shared account that is not zakatable never holds the result back" do
    house = account!("House", Property.new)
    AccountShare.create!(account: house, user: users(:sure_support_staff), permission: "full_control", include_in_finances: true)
    create_balance(account: house, date: @zakat_date, balance: 400_000)
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(house.id => [ [ :exempt, :balance ] ]))

    result = calculator.result

    assert_equal :not_due, result.status
    assert_empty result.ownership_needed
  end

  test "a member waits for the owner to set the shares and sees no figures" do
    joint = @family.accounts.create!(name: "Joint", accountable: Depository.new(subtype: "checking"), currency: "ILS",
      balance: 30_000, owner: users(:sure_support_staff))
    AccountShare.create!(account: joint, user: @user, permission: "full_control", include_in_finances: true)
    [ @start_date, @zakat_date ].each { |date| create_balance(account: joint, date: date, balance: 30_000) }
    Zakat::Madhhab.stubs(:for).returns(FakeRules.new(joint.id => [ [ :zakatable, :balance ] ]))

    result = calculator.result

    assert_equal :waiting_for_owner, result.status
    assert_equal [ joint ], result.waiting_on
    assert_nil result.zakat_due

    Zakat::Ownership.new(user: users(:sure_support_staff), family: @family).confirm_split!(joint, @user.id => 50)
    result = calculator.result

    assert_equal :not_due, result.status
    assert_equal Money.new(15_000, "ILS"), result.net
  end

  private
    # The E3 worked example: zakat 1,655, remaining 1,155, purify 300.
    def worked_example!
      wife = users(:sure_support_staff)
      Zakat::IslamicInstitutions.stubs(:entries).returns([ { "name" => "Example Islamic Bank", "aliases" => [], "domains" => [] } ])
      wallet = account!("Wallet", Depository.new(subtype: "cash"))
      joint = account!("Joint savings", Depository.new(subtype: "savings"))
      islamic = account!("Islamic savings", Depository.new(subtype: "savings"), institution_name: "Example Islamic Bank")
      checking = account!("Checking", Depository.new(subtype: "checking"))
      pension = account!("Pension", Investment.new(subtype: "pension"))
      house = account!("House", Property.new)
      car = account!("Car", Vehicle.new)
      watch = account!("Watch", OtherAsset.new)
      brokerage = account!("Brokerage", Investment.new(subtype: "brokerage"))
      visa = account!("Visa", CreditCard.new)
      car_loan = account!("Car loan", Loan.new)
      AccountShare.create!(account: joint, user: wife, permission: "full_control", include_in_finances: true)
      Zakat::Ownership.new(user: @user, family: @family).confirm_split!(joint, wife.id => 50)
      joint.entries.create!(date: @start_date + 30, name: "Interest", amount: -600, currency: "ILS",
        entryable: Transaction.new(investment_activity_label: "Interest"))
      shares = Security.create!(ticker: "ZKTSHR", name: "Example shares", asset_sub_class: "stock")
      brokerage.holdings.create!(security: shares, date: @zakat_date, qty: 10, price: 500, amount: 5_000, currency: "ILS")
      balances = {
        wallet => 30_000, joint => 20_000, islamic => 10_000, checking => 19_000, pension => 20_000,
        house => 400_000, car => 40_000, watch => 6_000, brokerage => [ 5_000, 0 ], visa => 3_000, car_loan => 15_000
      }
      balances.each do |account, (amount, cash)|
        [ @start_date, @zakat_date ].each { |date| create_balance(account: account, date: date, balance: amount, cash_balance: cash) }
      end

      settings = Zakat::Settings.new(@user)
      settings.update!(enabled: true, madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: @zakat_date)
      settings.answer!(:hold_to_sell, account: house, value: "no")
      settings.answer!(:hold_to_sell, account: car, value: "no")
      settings.answer!(:other_asset_kind, account: watch, value: "belongings")
      settings.answer!(:hold_to_sell, account: watch, value: "no")
      Zakat::Payments.new(user: @user, family: @family).record!(account: checking, amount: 500, date: @zakat_date - 60)
      { wife: wife, joint: joint, islamic: islamic, house: house, car: car, watch: watch, brokerage: brokerage, shares: shares, car_loan: car_loan }
    end

    def settings(**overrides)
      stub({ enabled?: true, madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: @zakat_date }.merge(overrides))
    end

    def calculator(settings: settings(), payments: @payments, interest_detector: nil)
      Zakat::Calculator.new(user: @user, family: @family, settings: settings, payments: payments, interest_detector: interest_detector)
    end

    def account!(name, accountable, currency: "ILS", balance: 0, **attrs)
      @family.accounts.create!(name: name, accountable: accountable, currency: currency, balance: balance, owner: @user, **attrs)
    end

    def converted(result, account, treatment)
      result.lines.find { |row| row.line.account == account && row.line.treatment == treatment }&.converted_amount
    end
end
