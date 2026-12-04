require "test_helper"

class Zakat::Madhhab::Hanafi::HawlTest < ActiveSupport::TestCase
  include BalanceTestHelper

  setup do
    ExchangeRate.stubs(:provider).returns(nil)
    @family = families(:empty)
    @user = users(:empty)
    @zakat_date = Date.new(2026, 6, 1)
    @start_date = @zakat_date - Zakat::Config.lunar_year_days
    @nisab = Money.new(25_500, "ILS")
    @bank = account!("Bank")
  end

  test "start date is one lunar year before the zakat date" do
    assert_equal @zakat_date - 354, hawl.start_date
  end

  test "below nisab at the start is not complete" do
    create_balance(account: @bank, date: @start_date, balance: 20_000)
    create_balance(account: @bank, date: @zakat_date, balance: 30_000)

    assert_not hawl.complete?
    assert_equal :below_nisab_at_start, hawl.reason
  end

  test "below nisab at the end is not complete" do
    create_balance(account: @bank, date: @start_date, balance: 30_000)
    create_balance(account: @bank, date: @zakat_date, balance: 20_000)

    assert_equal :below_nisab_at_end, hawl.reason
  end

  test "dipping below nisab mid-year without reaching zero keeps the year" do
    create_balance(account: @bank, date: @start_date, balance: 30_000)
    create_balance(account: @bank, date: @start_date + 100, balance: 1_000)
    create_balance(account: @bank, date: @zakat_date, balance: 30_000)

    checker = hawl
    assert checker.complete?
    assert_nil checker.reason
    assert_equal Money.new(30_000, "ILS"), checker.detail[:net_at_start]
    assert_equal @nisab, checker.detail[:nisab_at_end]
    assert_nil checker.detail[:reached_zero_on]
  end

  test "reaching zero mid-year breaks the year" do
    create_balance(account: @bank, date: @start_date, balance: 30_000)
    create_balance(account: @bank, date: @start_date + 100, balance: 0)
    create_balance(account: @bank, date: @start_date + 101, balance: 30_000)
    create_balance(account: @bank, date: @zakat_date, balance: 30_000)

    checker = hawl
    assert_not checker.complete?
    assert_equal :reached_zero, checker.reason
    assert_equal @start_date + 100, checker.detail[:reached_zero_on]
  end

  test "money received mid-year joins the year" do
    wallet = account!("Wallet")
    create_balance(account: @bank, date: @start_date, balance: 30_000)
    create_balance(account: wallet, date: @start_date + 200, balance: 5_000)

    checker = hawl(accounts: { @bank => :zakatable, wallet => :zakatable })
    assert checker.complete?
    assert_equal Money.new(35_000, "ILS"), checker.detail[:net_at_end]
  end

  test "a row before the year is carried forward to its first day" do
    create_balance(account: @bank, date: @start_date - 10, balance: 30_000)

    checker = hawl
    assert checker.complete?
    assert_equal Money.new(30_000, "ILS"), checker.detail[:net_at_start]
  end

  test "deductible accounts reduce the net but not the zero check" do
    card = account!("Visa", accountable: CreditCard.new)
    create_balance(account: @bank, date: @start_date, balance: 30_000)
    create_balance(account: card, date: @start_date, balance: 10_000)

    checker = hawl(accounts: { @bank => :zakatable, card => :deductible })
    assert_equal :below_nisab_at_start, checker.reason
    assert_equal Money.new(20_000, "ILS"), checker.detail[:net_at_start]
  end

  test "accounts in another currency are converted on each day" do
    usd = account!("Dollars", currency: "USD")
    create_balance(account: usd, date: @start_date, balance: 10_000)
    ExchangeRate.insert_all((@start_date..@zakat_date).map { |date|
      { from_currency: "USD", to_currency: "ILS", rate: 3, date: date }
    })

    checker = hawl(accounts: { usd => :zakatable })
    assert checker.complete?
    assert_equal Money.new(30_000, "ILS"), checker.detail[:net_at_end]
  end

  test "a missing exchange rate is missing prices, never zero" do
    usd = account!("Dollars", currency: "USD")
    create_balance(account: usd, date: @start_date, balance: 10_000)

    assert_equal :missing_prices, hawl(accounts: { usd => :zakatable }).reason
  end

  test "a missing nisab price is missing prices" do
    create_balance(account: @bank, date: @start_date, balance: 30_000)

    checker = hawl(nisab_on: ->(_date) { nil })
    assert_equal :missing_prices, checker.reason
  end

  test "each account counts at the user's share, minus held interest at the start and end" do
    create_balance(account: @bank, date: @start_date, balance: 60_000)

    checker = Zakat::Madhhab::Hanafi::Hawl.new(
      accounts: { @bank => :zakatable }, currency: "ILS", zakat_date: @zakat_date, nisab_on: ->(_date) { @nisab },
      percents: { @bank.id => BigDecimal(50) },
      interest_on: ->(_account, _date) { Money.new(2_000, "ILS") }, interest_accounts: [ @bank ]
    )

    assert checker.complete?
    assert_equal Money.new(29_000, "ILS"), checker.detail[:net_at_start]
    assert_equal Money.new(29_000, "ILS"), checker.detail[:net_at_end]
  end

  test "the last day takes its value from the valuation" do
    create_balance(account: @bank, date: @start_date, balance: 30_000)
    valuation = stub(balance: Money.new(40_000, "ILS"))

    checker = Zakat::Madhhab::Hanafi::Hawl.new(
      accounts: { @bank => :zakatable }, currency: "ILS", zakat_date: @zakat_date, nisab_on: ->(_date) { @nisab },
      valuation: valuation
    )

    assert_equal Money.new(30_000, "ILS"), checker.detail[:net_at_start]
    assert_equal Money.new(40_000, "ILS"), checker.detail[:net_at_end]
  end

  test "interest without an exchange rate is missing prices, never zero" do
    create_balance(account: @bank, date: @start_date, balance: 30_000)
    no_rate = ->(_account, date) { raise Money::ConversionError.new(from_currency: "USD", to_currency: "ILS", date: date) }

    checker = Zakat::Madhhab::Hanafi::Hawl.new(
      accounts: { @bank => :zakatable }, currency: "ILS", zakat_date: @zakat_date, nisab_on: ->(_date) { @nisab },
      interest_on: no_rate, interest_accounts: [ @bank ]
    )

    assert_equal :missing_prices, checker.reason
  end

  private
    def account!(name, currency: "ILS", accountable: Depository.new)
      @family.accounts.create!(name: name, accountable: accountable, currency: currency, balance: 0, owner: @user)
    end

    def hawl(accounts: { @bank => :zakatable }, nisab_on: ->(_date) { @nisab })
      Zakat::Madhhab::Hanafi::Hawl.new(accounts: accounts, currency: "ILS", zakat_date: @zakat_date, nisab_on: nisab_on)
    end
end
