require "test_helper"

class Zakat::ValuationTest < ActiveSupport::TestCase
  include BalanceTestHelper

  setup do
    @family = families(:empty)
    @as_of = Date.new(2026, 6, 1)
    @bank = @family.accounts.create!(name: "Bank", accountable: Depository.new, currency: "USD", balance: 20_000, owner: users(:empty))
    @brokerage = @family.accounts.create!(name: "Brokerage", accountable: Investment.new, currency: "USD", balance: 0, owner: users(:empty))
  end

  test "values come from the latest row on or before the date, never today's balance" do
    create_balance(account: @bank, date: @as_of - 10, balance: 30_000, cash_balance: 25_000)
    create_balance(account: @bank, date: @as_of + 60, balance: 20_000)
    Account.any_instance.expects(:balance).never
    Account.any_instance.expects(:cash_balance).never

    valuation = Zakat::Valuation.new(as_of: @as_of, accounts: [ @bank ])

    assert_equal @as_of, valuation.as_of
    assert valuation.existed?(@bank)
    assert_equal Money.new(30_000, "USD"), valuation.balance(@bank)
    assert_equal Money.new(25_000, "USD"), valuation.cash_balance(@bank)
  end

  test "an account with no row on or before the date did not exist" do
    create_balance(account: @bank, date: @as_of + 1, balance: 5_000)

    valuation = Zakat::Valuation.new(as_of: @as_of, accounts: [ @bank ])

    assert_not valuation.existed?(@bank)
    assert_equal Money.new(0, "USD"), valuation.balance(@bank)
    assert_empty valuation.holdings(@bank)
  end

  test "rows in another currency are not the account's value" do
    create_balance(account: @bank, date: @as_of, balance: 30_000)
    create_balance(account: @bank, date: @as_of, balance: 99_000, currency: "EUR")

    assert_equal Money.new(30_000, "USD"), Zakat::Valuation.new(as_of: @as_of).balance(@bank)
  end

  test "holdings are the rows of the latest holdings date on or before the date, without zero quantities" do
    aapl = securities(:aapl)
    msft = securities(:msft)
    holding!(aapl, @as_of - 5, qty: 10, amount: 1_500)
    kept = holding!(aapl, @as_of - 2, qty: 12, amount: 1_800)
    holding!(msft, @as_of - 2, qty: 0, amount: 0)
    holding!(aapl, @as_of + 3, qty: 20, amount: 3_000)

    valuation = Zakat::Valuation.new(as_of: @as_of, accounts: [ @bank, @brokerage ])

    assert_equal [ kept ], valuation.holdings(@brokerage)
    assert_empty valuation.holdings(@bank)
  end

  test "preloading reads each table once for all accounts" do
    create_balance(account: @bank, date: @as_of, balance: 1_000)
    create_balance(account: @brokerage, date: @as_of, balance: 2_000)
    valuation = Zakat::Valuation.new(as_of: @as_of, accounts: [ @bank, @brokerage ])

    assert_no_queries do
      valuation.balance(@bank)
      valuation.balance(@brokerage)
      valuation.holdings(@brokerage)
    end
  end

  private
    def holding!(security, date, qty:, amount:)
      @brokerage.holdings.create!(security: security, date: date, qty: qty, price: qty.zero? ? 0 : amount / qty, amount: amount, currency: "USD")
    end
end
