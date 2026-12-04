require "test_helper"

class Account::OwnershipTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:depository) # owned by family_admin, shared with family_member
    @owner = users(:family_admin)
    @member = users(:family_member)
  end

  test "an account without shares belongs fully to its owner" do
    assert_equal 100, @account.ownership.percent_for(@owner)
    assert_equal 0, @account.ownership.percent_for(@member)
  end

  test "the owner keeps what the members don't hold" do
    @account.ownership.replace!(@member.id => "40")

    ownership = @account.reload.ownership
    assert_equal 60, ownership.percent_for(@owner)
    assert_equal 40, ownership.percent_for(@member)
    assert_equal({ @owner.id => 60, @member.id => 40 }, ownership.breakdown)
  end

  test "a blank or zero share removes the member's row" do
    @account.ownership.replace!(@member.id => 40)
    @account.ownership.replace!(@member.id => "")

    assert_equal 0, @account.account_ownerships.count
    assert_equal 100, @account.reload.ownership.percent_for(@owner)
  end

  test "a row for the owner is ignored" do
    @account.ownership.replace!(@owner.id => 30)

    assert_equal 0, @account.account_ownerships.count
  end

  test "rejects a total above 100, a member it isn't shared with, and a non-number" do
    other = users(:empty)

    assert_raises(Account::Ownership::InvalidShare) { @account.ownership.replace!(@member.id => 101) }
    assert_raises(Account::Ownership::InvalidShare) { @account.ownership.replace!(other.id => 10) }
    assert_raises(Account::Ownership::InvalidShare) { @account.ownership.replace!(@member.id => "abc") }
    assert_equal 0, @account.account_ownerships.count
  end

  test "unsharing a member returns their share to the owner" do
    @account.ownership.replace!(@member.id => 50)
    @account.account_shares.where(user: @member).destroy_all

    assert_equal 100, @account.reload.ownership.percent_for(@owner)
    assert_equal 0, @account.ownership.percent_for(@member)
  end

  test "the database refuses a share outside 0 to 100" do
    assert_raises(ActiveRecord::StatementInvalid) do
      AccountOwnership.insert_all!([ { account_id: @account.id, user_id: @member.id, percent: 150 } ])
    end
  end
end
