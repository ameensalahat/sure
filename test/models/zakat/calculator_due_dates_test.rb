require "test_helper"

# The zakat date repeats every lunar year; before it the result is an
# estimate from today's values, after it the values of the due date count.
class Zakat::CalculatorDueDatesTest < ActiveSupport::TestCase
  include BalanceTestHelper

  setup do
    ExchangeRate.stubs(:provider).returns(nil)
    @family = families(:empty)
    @family.update!(currency: "ILS")
    @user = users(:empty)
    @year = Zakat::Config.lunar_year_days
    @today = Date.new(2025, 12, 1)
    # Nisab 10,000 for 85 g of gold. Prices exist only up to today.
    ExchangeRate.insert_all((Date.new(2023, 1, 1)..@today).map do |date|
      { from_currency: "XAU", to_currency: "ILS", rate: BigDecimal("3659.2353"), date: date }
    end)
    @bank = @family.accounts.create!(name: "Bank", accountable: Depository.new(subtype: "checking"), currency: "ILS", balance: 0, owner: @user)
    create_balance(account: @bank, date: Date.new(2023, 1, 1), balance: 20_000)
  end

  test "a zakat date in the settings moves forward one lunar year at a time" do
    anchor = Date.new(2024, 1, 10)
    settings!(anchor)

    result = calculator.result

    assert_equal anchor + @year, result.zakat_date
    assert_equal anchor + 2 * @year, result.next_due_date
    assert_not result.estimate
  end

  test "after the due date the values of the due date count, not today's" do
    due = Date.new(2025, 6, 1)
    settings!(due)
    create_balance(account: @bank, date: due + 30, balance: 90_000)

    result = calculator.result

    assert_equal [ due, :due, Money.new(500, "ILS") ], [ result.zakat_date, result.status, result.zakat_due ]
  end

  test "the next due date is estimated from today's values, and early payment is allowed" do
    due = Date.new(2025, 6, 1)
    settings!(due)
    create_balance(account: @bank, date: due + 30, balance: 40_000)

    upcoming = calculator.result.upcoming

    assert_equal [ due + @year, true, true ], [ upcoming.zakat_date, upcoming.estimate, upcoming.early_payment ]
    assert_equal [ :due, Money.new(1_000, "ILS") ], [ upcoming.status, upcoming.zakat_due ]
  end

  test "before the first due date the result is an estimate, and payments made now count toward it" do
    due = @today + 60
    settings!(due)
    Zakat::Payments.new(user: @user, family: @family).record!(account: @bank, amount: 100, date: @today)
    create_balance(account: @bank, date: @today, balance: 19_900)

    result = calculator.result

    assert result.estimate
    assert_nil result.upcoming
    assert_equal [ due, :due, Money.new(500, "ILS"), Money.new(100, "ILS"), Money.new(400, "ILS") ],
      [ result.zakat_date, result.status, result.zakat_due, result.already_paid, result.remaining ]
  end

  test "a given zakat date is used as it is, without an estimate of the next year" do
    settings!(Date.new(2024, 1, 10))

    result = Zakat::Calculator.new(user: @user.reload, family: @family, zakat_date: Date.new(2024, 6, 1), today: @today, upcoming: false).result

    assert_equal Date.new(2024, 6, 1), result.zakat_date
    assert_nil result.upcoming
  end

  private
    def settings!(zakat_date)
      Zakat::Settings.new(@user).update!(enabled: true, madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: zakat_date)
    end

    def calculator
      Zakat::Calculator.new(user: @user.reload, family: @family, today: @today)
    end
end
