require "test_helper"

# The product owner's example, with a nisab of 10,000: wealth reaches nisab
# on 2023-11-01, so the first zakat is due one lunar year later on the
# 20,000 held then; each next year starts on the previous zakat date.
class Zakat::PastYearsTest < ActiveSupport::TestCase
  include BalanceTestHelper

  setup do
    ExchangeRate.stubs(:provider).returns(nil)
    @family = families(:empty)
    @family.update!(currency: "ILS")
    @user = users(:empty)
    @year = Zakat::Config.lunar_year_days
    # 117.6470588 per gram of gold: nisab 10,000 for 85 g.
    ExchangeRate.insert_all((Date.new(2022, 12, 1)..Date.new(2026, 12, 31)).map do |date|
      { from_currency: "XAU", to_currency: "ILS", rate: BigDecimal("3659.2353"), date: date }
    end)
    Zakat::Settings.new(@user).update!(enabled: true, madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: Date.new(2024, 10, 20))
    @bank = @family.accounts.create!(name: "Bank", accountable: Depository.new(subtype: "checking"), currency: "ILS", balance: 0, owner: @user)
    {
      Date.new(2023, 1, 1) => 5_000, Date.new(2023, 11, 1) => 11_000, Date.new(2024, 5, 1) => 20_000,
      Date.new(2024, 12, 1) => 5_000, Date.new(2025, 1, 1) => 30_000
    }.each { |date, balance| create_balance(account: @bank, date: date, balance: balance) }
  end

  test "each year is calculated on its own zakat date with that date's values" do
    years = past_years(count: 5, today: Date.new(2025, 12, 1)).years

    first_due = Date.new(2023, 11, 1) + @year
    assert_equal [ [ Date.new(2023, 11, 1), first_due ], [ first_due, first_due + @year ] ], years.map { |year| [ year.start_date, year.zakat_date ] }
    assert_equal [ :due, :due ], years.map { |year| year.result.status }
    assert_equal [ Money.new(500, "ILS"), Money.new(750, "ILS") ], years.map { |year| year.result.zakat_due }
    assert_equal [ Money.new(500, "ILS"), Money.new(750, "ILS") ], years.map { |year| year.result.remaining }
  end

  test "under Hanafi a dip below nisab inside the year does not break it" do
    second = past_years(count: 5, today: Date.new(2025, 12, 1)).years.last

    assert_equal Date.new(2023, 11, 1) + @year, second.start_date
  end

  test "a rule set where nisab breaks the year starts again when wealth reaches nisab" do
    Zakat::Madhhab::Hanafi.any_instance.stubs(:hawl_breaks_below_nisab?).returns(true)

    hawls = Zakat::FirstZakatDate.new(user: @user, family: @family, today: Date.new(2026, 1, 1)).hawls

    assert_equal [ Date.new(2023, 11, 1), Date.new(2025, 1, 1), Date.new(2025, 1, 1) + @year ], hawls.map(&:start_date)
    assert_equal [ true, true, false ], hawls.map(&:complete)
  end

  test "only the last chosen number of years, and a payment in a year counts toward it" do
    first_due = Date.new(2023, 11, 1) + @year
    Zakat::Payments.new(user: @user, family: @family).record!(account: @bank, amount: 200, date: first_due + 30)
    create_balance(account: @bank, date: Date.new(2025, 1, 2), balance: 29_800)

    years = past_years(count: 1, today: Date.new(2025, 12, 1)).years

    assert_equal [ first_due + @year ], years.map(&:zakat_date)
    assert_equal Money.new(200, "ILS"), years.first.result.already_paid
    assert_equal Money.new(550, "ILS"), years.first.result.remaining
  end

  test "the total still owed adds up the due years" do
    assert_equal Money.new(1_250, "ILS"), past_years(count: 2, today: Date.new(2025, 12, 1)).total_remaining
  end

  test "no completed year gives an empty list" do
    assert_empty past_years(count: 3, today: Date.new(2024, 6, 1)).years
  end

  test "the number of years is kept between 1 and 30" do
    assert_equal 1, past_years(count: 0, today: Date.current).count
    assert_equal 30, past_years(count: 500, today: Date.current).count
  end

  private
    def past_years(count:, today:)
      Zakat::PastYears.new(user: @user.reload, family: @family, count: count, today: today)
    end
end
