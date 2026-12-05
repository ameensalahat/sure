require "test_helper"

class Zakat::FirstZakatDateTest < ActiveSupport::TestCase
  include BalanceTestHelper

  class Rules
    def initialize(treatments) = @treatments = treatments
    def deduct_debts? = true

    def classify(account, settings:, valuation:)
      [ Zakat::Line.new(account: account, label: account.name, treatment: @treatments.fetch(account.id),
          amount: valuation.balance(account), reason: nil, question_key: nil, evidence: "test") ]
    end
  end

  setup do
    ExchangeRate.stubs(:provider).returns(nil)
    @family = families(:empty)
    @family.update!(currency: "ILS")
    @user = users(:empty)
    @first = Date.new(2025, 1, 1)
    @year = Zakat::Config.lunar_year_days
    @bank = account!("Bank")
    # 300 per gram of gold: nisab 25,500.
    ExchangeRate.insert_all(((@first - 5)..(@first + 900)).map do |date|
      { from_currency: "XAU", to_currency: "ILS", rate: BigDecimal("9331.05"), date: date }
    end)
    Zakat::Madhhab.stubs(:for).returns(Rules.new(@bank.id => :zakatable))
  end

  test "the first year at or above nisab on both ends is the suggestion" do
    create_balance(account: @bank, date: @first, balance: 10_000)
    create_balance(account: @bank, date: @first + 50, balance: 30_000)

    suggestion = finder(today: @first + 500).suggestion

    assert_equal @first + 50, suggestion.start_date
    assert_equal @first + 50 + @year, suggestion.zakat_date
    assert suggestion.complete
  end

  test "reaching zero starts the search over" do
    create_balance(account: @bank, date: @first, balance: 30_000)
    create_balance(account: @bank, date: @first + 100, balance: 0)
    create_balance(account: @bank, date: @first + 101, balance: 30_000)

    suggestion = finder(today: @first + 600).suggestion

    assert_equal @first + 101, suggestion.start_date
    assert_equal @first + 101 + @year, suggestion.zakat_date
  end

  test "below nisab on the last day is no completed year" do
    create_balance(account: @bank, date: @first, balance: 30_000)
    create_balance(account: @bank, date: @first + 300, balance: 10_000)

    assert_nil finder(today: @first + 400).suggestion
  end

  test "a year still running gives its future end date" do
    create_balance(account: @bank, date: @first, balance: 30_000)

    suggestion = finder(today: @first + 100).suggestion

    assert_equal @first, suggestion.start_date
    assert_equal @first + @year, suggestion.zakat_date
    assert_not suggestion.complete
  end

  test "debts count against the net" do
    card = account!("Card", CreditCard.new)
    Zakat::Madhhab.stubs(:for).returns(Rules.new(@bank.id => :zakatable, card.id => :deductible))
    create_balance(account: @bank, date: @first, balance: 30_000)
    create_balance(account: card, date: @first, balance: 10_000)
    create_balance(account: card, date: @first + 200, balance: 0)

    assert_equal @first + 200, finder(today: @first + 600).suggestion.start_date
  end

  test "an account without an exchange rate is left out, as the calculator leaves it out" do
    euros = account!("Euro savings", Depository.new(subtype: "savings"))
    euros.update!(currency: "EUR")
    Zakat::Madhhab.stubs(:for).returns(Rules.new(@bank.id => :zakatable, euros.id => :zakatable))
    create_balance(account: @bank, date: @first, balance: 30_000)
    create_balance(account: euros, date: @first, balance: 50_000)

    suggestion = finder(today: @first + 500).suggestion

    assert_equal @first, suggestion.start_date
    assert suggestion.complete
  end

  test "no nisab basis or no gold price is no suggestion" do
    create_balance(account: @bank, date: @first, balance: 30_000)

    assert_nil finder(today: @first + 500, nisab_basis: nil).suggestion
    ExchangeRate.where(from_currency: "XAU").delete_all
    assert_nil finder(today: @first + 500).suggestion
  end

  test "reads the balance history in one query" do
    create_balance(account: @bank, date: @first, balance: 30_000)
    finder = finder(today: @first + 500)

    assert_queries_match(/"balances"."date", "balances"."end_balance"/, count: 1) { finder.suggestion }
  end

  private
    def account!(name, accountable = Depository.new(subtype: "checking"))
      @family.accounts.create!(name: name, accountable: accountable, currency: "ILS", balance: 0, owner: @user)
    end

    def finder(today:, nisab_basis: "gold_85g")
      Zakat::FirstZakatDate.new(user: @user, family: @family, today: today,
        settings: stub(nisab_basis: nisab_basis, madhhab: "hanafi"))
    end
end
