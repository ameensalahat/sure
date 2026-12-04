require "test_helper"

class Zakat::PurificationsTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = accounts(:depository)
    @purifications = Zakat::Purifications.new(user: @user, family: @family)
  end

  test "category finds nothing and creates nothing for a family without one" do
    assert_no_difference "Category.count" do
      assert_nil @purifications.category
    end
  end

  test "record! creates the category once and positive entries" do
    assert_difference "Category.count", 1 do
      @purifications.record!(account: @account, amount: 300, date: Date.current)
      @purifications.record!(account: @account, amount: "20.5", date: Date.current)
    end

    entries = @account.entries.where(name: Zakat::Purifications::CATEGORY_NAME).order(:amount)
    assert_equal [ BigDecimal("20.5"), 300 ], entries.map(&:amount)
    assert entries.all? { |entry| entry.entryable.category == @purifications.category }
    assert_not_equal Zakat::Payments::CATEGORY_NAME, @purifications.category.name
  end

  test "record! rejects an account the user does not own" do
    foreign = Account.create!(
      family: @family, owner: users(:family_member), name: "Theirs", balance: 1, currency: "USD", accountable: Depository.new
    )

    assert_no_difference [ "Entry.count", "Category.count" ] do
      assert_raises(ArgumentError) { @purifications.record!(account: foreign, amount: 10, date: Date.current) }
    end
  end

  test "record! rejects a zero or negative amount" do
    assert_no_difference [ "Entry.count", "Category.count" ] do
      [ 0, -5 ].each do |amount|
        assert_raises(ArgumentError) { @purifications.record!(account: @account, amount: amount, date: Date.current) }
      end
    end
  end
end
