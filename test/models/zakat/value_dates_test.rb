require "test_helper"

class Zakat::ValueDatesTest < ActiveSupport::TestCase
  setup do
    @family = families(:empty)
    @user = users(:empty)
    @as_of = Date.new(2026, 6, 1)
  end

  test "a manually valued account is as old as its latest valuation on or before the date" do
    house = account!("House", Property.new)
    valuation_entry!(house, @as_of - 200)
    valuation_entry!(house, @as_of - 400)
    valuation_entry!(house, @as_of + 10)

    assert_equal @as_of - 200, dates([ house ]).for(line(house))
  end

  test "holdings are as old as their oldest real price, and cash has no date" do
    brokerage = account!("Brokerage", Investment.new)
    fresh = security!("ZKTA")
    old = security!("ZKTB")
    [ fresh, old ].each { |security| brokerage.holdings.create!(security: security, date: @as_of, qty: 1, price: 10, amount: 10, currency: "USD") }
    Security::Price.create!(security: fresh, date: @as_of - 3, price: 10, currency: "USD")
    Security::Price.create!(security: fresh, date: @as_of, price: 10, currency: "USD", carried_forward: true)
    Security::Price.create!(security: old, date: @as_of - 120, price: 10, currency: "USD")
    value_dates = dates([ brokerage ])

    assert_equal @as_of - 120, value_dates.for(line(brokerage, label: I18n.t("zakat.line_parts.remaining_holdings", name: "Brokerage")))
    assert_equal @as_of - 3, value_dates.for(line(brokerage, security: fresh))
    assert_nil value_dates.for(line(brokerage, label: I18n.t("zakat.line_parts.cash", name: "Brokerage")))
  end

  test "a bank balance has no value date" do
    bank = account!("Bank", Depository.new)

    assert_nil dates([ bank ]).for(line(bank))
  end

  private
    def account!(name, accountable)
      @family.accounts.create!(name: name, accountable: accountable, currency: "USD", balance: 0, owner: @user)
    end

    def security!(ticker)
      Security.create!(ticker: ticker, name: ticker)
    end

    def valuation_entry!(account, date)
      account.entries.create!(date: date, name: "Value", amount: 100_000, currency: "USD", entryable: Valuation.new(kind: "reconciliation"))
    end

    def dates(accounts)
      Zakat::ValueDates.new(accounts: accounts, valuation: Zakat::Valuation.new(as_of: @as_of, accounts: accounts))
    end

    def line(account, label: account.name, security: nil)
      Zakat::Line.new(account: account, security: security, label: label, treatment: :zakatable,
        amount: Money.new(10, "USD"), reason: nil, question_key: nil, evidence: "test")
    end
end
