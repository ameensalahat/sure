require "test_helper"

class Zakat::OwnershipTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @owner = users(:family_admin)
    @member = users(:family_member)
    @account = accounts(:depository) # owned by family_admin, shared with family_member
  end

  test "the owner's accounts count at 100% until a member holds a share" do
    ownership = Zakat::Ownership.new(user: @owner, family: @family)

    assert_includes ownership.accounts, @account
    assert_equal 100, ownership.percent_for(@account)
    assert_not_includes Zakat::Ownership.new(user: @member, family: @family).accounts, @account
  end

  test "a member's share brings the account into their zakat" do
    @account.ownership.replace!(@member.id => 25)

    member = Zakat::Ownership.new(user: @member, family: @family)
    assert_includes member.accounts, @account
    assert_equal 25, member.percents[@account.id]
    assert_equal 75, Zakat::Ownership.new(user: @owner, family: @family).percents[@account.id]
  end

  test "an owner who gave away everything pays nothing on it" do
    @account.ownership.replace!(@member.id => 100)

    assert_not_includes Zakat::Ownership.new(user: @owner, family: @family).accounts, @account
  end

  test "sharing alone gives no share" do
    assert @account.account_shares.exists?(user: @member)

    assert_not_includes Zakat::Ownership.new(user: @member, family: @family).accounts, @account
  end
end
