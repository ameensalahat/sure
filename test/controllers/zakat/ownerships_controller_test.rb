require "test_helper"

class Zakat::OwnershipsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: { "preview_features_enabled" => true, "religion" => "islam", "zakat" => { "enabled" => true } })
    @member = users(:family_member)
    @account = accounts(:depository) # owned by family_admin, shared with family_member
  end

  test "the owner saves the split and it is confirmed" do
    patch zakat_ownership_url(@account), params: { zakat_ownership: { members: { @member.id => "40" } } }

    assert_redirected_to zakat_path
    assert_equal I18n.t("zakat.ownerships.update.success"), flash[:notice]
    assert_equal 40, @account.reload.ownership.percent_for(@member)
    assert_equal 60, @account.ownership.percent_for(@user)
    assert_not ownership.needs_split?(@account)
  end

  test "all mine keeps 100% for the owner and is confirmed" do
    @account.ownership.replace!(@member.id => 30)

    patch zakat_ownership_url(@account), params: { all_mine: "1", zakat_ownership: { members: { @member.id => "30" } } }

    assert_redirected_to zakat_path
    assert_equal 100, @account.reload.ownership.percent_for(@user)
    assert_equal 0, @account.account_ownerships.count
    assert_not ownership.needs_split?(@account)
  end

  test "a member cannot set the shares of someone else's account" do
    @account.update!(owner: @member)

    patch zakat_ownership_url(@account), params: { all_mine: "1" }

    assert_redirected_to zakat_path
    assert_equal I18n.t("zakat.ownerships.update.not_owner"), flash[:alert]
    assert_nil Zakat::Ownership.marker_for(@account.reload)
  end

  test "a total above 100 saves nothing" do
    patch zakat_ownership_url(@account), params: { zakat_ownership: { members: { @member.id => "120" } } }

    assert_redirected_to zakat_path
    assert_match "Shares were not saved", flash[:alert]
    assert_equal 0, @account.account_ownerships.count
    assert ownership.needs_split?(@account.reload)
  end

  test "an account outside the family is not found" do
    other = accounts(:depository).dup.tap { |account| account.id = SecureRandom.uuid }

    patch zakat_ownership_url(other), params: { all_mine: "1" }

    assert_redirected_to zakat_path
    assert_equal I18n.t("zakat.ownerships.update.not_found"), flash[:alert]
  end

  test "needs preview access and zakat turned on" do
    @user.update!(preferences: { "preview_features_enabled" => true, "religion" => "islam", "zakat" => { "enabled" => false } })
    patch zakat_ownership_url(@account), params: { all_mine: "1" }
    assert_redirected_to edit_zakat_settings_path

    @user.update!(preferences: { "preview_features_enabled" => false })
    patch zakat_ownership_url(@account), params: { all_mine: "1" }
    assert_redirected_to root_path

    assert ownership.needs_split?(@account.reload)
  end

  private
    def ownership
      Zakat::Ownership.new(user: @user, family: @user.family)
    end
end
