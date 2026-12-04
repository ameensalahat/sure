require "test_helper"

class Zakat::InterestDetectorTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = Account.create!(
      family: @family, owner: @user, name: "Savings", balance: 10_000, currency: "USD",
      accountable: Depository.new(subtype: "savings")
    )
    @detector = Zakat::InterestDetector.new(@account)
    @today = Date.current
  end

  test "finds inflows labelled Interest" do
    add_entry(-120, label: "Interest")
    add_entry(-80, label: "Dividend")

    assert_equal Money.new(120, "USD"), @detector.interest_received(as_of: @today)
  end

  test "finds inflows in a category named like Plaid's interest aliases" do
    Zakat::InterestDetector.category_aliases.each do |name|
      add_entry(-10, category: category_named(name.titleize))
    end

    assert_equal Money.new(10 * Zakat::InterestDetector.category_aliases.size, "USD"), @detector.interest_received(as_of: @today)
  end

  test "an entry both labelled and categorized counts once" do
    add_entry(-50, label: "Interest", category: category_named("Interest"))

    assert_equal Money.new(50, "USD"), @detector.interest_received(as_of: @today)
  end

  test "finds trades labelled Interest" do
    security = Security.create!(ticker: "ZI#{SecureRandom.hex(2).upcase}")
    @account.entries.create!(
      date: @today - 1, name: "Interest", amount: -30, currency: "USD",
      entryable: Trade.new(security: security, qty: 0, price: 0, currency: "USD", investment_activity_label: "Interest")
    )

    assert_equal Money.new(30, "USD"), @detector.interest_received(as_of: @today)
  end

  test "ignores outflows, excluded entries, other accounts and later dates" do
    add_entry(40, label: "Interest")
    add_entry(-25, label: "Interest", excluded: true)
    add_entry(-60, label: "Interest", date: @today + 1)
    other = Account.create!(family: @family, owner: @user, name: "Other", balance: 1, currency: "USD", accountable: Depository.new)
    other.entries.create!(date: @today - 1, name: "Interest", amount: -70, currency: "USD", entryable: Transaction.new(investment_activity_label: "Interest"))

    assert_equal Money.new(0, "USD"), @detector.interest_received(as_of: @today)
  end

  test "purifications reduce the outstanding interest, never below zero" do
    add_entry(-300, label: "Interest")
    assert_equal Money.new(300, "USD"), @detector.outstanding_interest(as_of: @today)

    Zakat::Purifications.new(user: @user, family: @family).record!(account: @account, amount: 100, date: @today - 1)
    assert_equal Money.new(100, "USD"), @detector.purified(as_of: @today)
    assert_equal Money.new(200, "USD"), @detector.outstanding_interest(as_of: @today)

    Zakat::Purifications.new(user: @user, family: @family).record!(account: @account, amount: 500, date: @today - 1)
    assert_equal Money.new(0, "USD"), @detector.outstanding_interest(as_of: @today)
  end

  test "nothing purified without the category, and nothing is created" do
    assert_no_difference "Category.count" do
      assert_equal Money.new(0, "USD"), @detector.purified(as_of: @today)
    end
  end

  test "interest in another currency is converted, and a missing rate raises" do
    add_entry(-100, label: "Interest", currency: "EUR")

    assert_raises(Money::ConversionError) { @detector.interest_received(as_of: @today) }

    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: @today - 1, rate: 1.1)
    assert_equal Money.new(110, "USD"), @detector.interest_received(as_of: @today)
  end

  private
    def add_entry(amount, label: nil, category: nil, excluded: false, date: @today - 1, currency: "USD")
      @account.entries.create!(
        date: date, name: "Entry", amount: amount, currency: currency, excluded: excluded,
        entryable: Transaction.new(investment_activity_label: label, category: category)
      )
    end

    def category_named(name)
      @family.categories.find_by(name: name) || @family.categories.create!(name: name, color: Category::COLORS.first, lucide_icon: "circle")
    end
end
