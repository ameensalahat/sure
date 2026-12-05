require "test_helper"

class Demo::ZakatGeneratorTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @family = @user.family
    @shared = @family.accounts.create!(name: Demo::ZakatGenerator::SHARED, owner: @user, balance: 5_000, currency: "USD",
      accountable: Depository.new(subtype: "checking"))
    @generator = Demo::ZakatGenerator.new(@user)
  end

  test "the review asks for two kinds and one intention, and only the shared account asks for shares" do
    @generator.generate!
    @user.reload

    review = Zakat::Questions.new(user: @user, family: @family, accounts: Zakat::Ownership.new(user: @user, family: @family).accounts).review
    asked = review.map { |question| [ question.key, question.account.name ] }
    assert_includes asked, [ :other_asset_kind, Demo::ZakatGenerator::JEWELRY ]
    assert_includes asked, [ :other_asset_kind, Demo::ZakatGenerator::LOAN ]
    assert_includes asked, [ :hold_to_sell, Demo::ZakatGenerator::LAND ]

    ownership = Zakat::Ownership.new(user: @user, family: @family)
    assert ownership.needs_split?(@shared)
    assert_equal [ @shared ], @family.accounts.where(owner: @user).select { |account| ownership.needs_split?(account) }
    assert @user.religion_islam?
    assert_not @user.show_ai_sidebar?
    assert Zakat::Settings.new(@user).enabled?
  end

  test "running it again clears the answers and the kinds chosen" do
    @generator.generate!
    jewelry = @family.accounts.find_by!(name: Demo::ZakatGenerator::JEWELRY)
    Zakat::Settings.new(@user.reload).answer!(:other_asset_kind, account: jewelry, value: "gold_silver")
    jewelry.update!(subtype: "gold_silver")

    assert_no_difference -> { @family.accounts.count } do
      @generator.generate!
    end

    assert_nil jewelry.reload.subtype
    assert_nil Zakat::Settings.new(@user.reload).answer_for(:other_asset_kind, account: jewelry)
  end
end
