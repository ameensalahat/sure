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
  test "a shared account needs a split until its owner confirms one" do
    ownership = Zakat::Ownership.new(user: @owner, family: @family)
    assert ownership.needs_split?(@account)

    ownership.confirm_split!(@account, @member.id => 30)

    assert_not ownership.needs_split?(@account.reload)
    assert_equal 30, @account.ownership.percent_for(@member)
    marker = @owner.reload.preferences.dig(Zakat::Ownership::MARKER_KEY, @account.id)
    assert_equal [ @member.id ], marker["member_ids"]
    assert marker["confirmed_at"].present?
  end

  test "all mine keeps 100% for the owner and still confirms" do
    @account.ownership.replace!(@member.id => 30)
    ownership = Zakat::Ownership.new(user: @owner, family: @family)

    ownership.confirm_split!(@account, {})

    assert_equal 100, @account.reload.ownership.percent_for(@owner)
    assert_equal 0, @account.account_ownerships.count
    assert_not ownership.needs_split?(@account)
  end

  test "a change in the members asks again; the same members do not" do
    ownership = Zakat::Ownership.new(user: @owner, family: @family)
    share = @account.account_shares.find_by!(user: @member)
    share.destroy!
    ownership.confirm_split!(@account.reload, {})

    AccountShare.create!(account: @account, user: @member, permission: "read_only", include_in_finances: true)
    assert ownership.needs_split?(@account.reload)

    ownership.confirm_split!(@account, {})
    assert_not ownership.needs_split?(@account.reload)
  end

  test "an account shared with nobody never needs a split" do
    @account.account_shares.destroy_all

    assert_not Zakat::Ownership.new(user: @owner, family: @family).needs_split?(@account.reload)
  end

  test "only the owner confirms a split" do
    assert_raises(Account::Ownership::InvalidShare) do
      Zakat::Ownership.new(user: @member, family: @family).confirm_split!(@account, {})
    end
    assert_nil @owner.reload.preferences&.dig(Zakat::Ownership::MARKER_KEY)
  end

  test "a split above 100% saves nothing" do
    assert_raises(Account::Ownership::InvalidShare) do
      Zakat::Ownership.new(user: @owner, family: @family).confirm_split!(@account, @member.id => 120)
    end
    assert_equal 0, @account.account_ownerships.count
    assert_nil @owner.reload.preferences&.dig(Zakat::Ownership::MARKER_KEY)
  end
end
