require "test_helper"

# The zakat ownership share on the sharing page (preview only).
class AccountSharingsOwnershipTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @owner = users(:family_admin)
    @member = users(:family_member)
    @account = accounts(:depository) # shared with family_member
  end

  test "preview users see the share field and what the owner keeps" do
    enable_preview
    @account.ownership.replace!(@member.id => 30)

    get account_sharing_url(@account)

    assert_response :success
    assert_select "input[name=?][value=?]", "sharing[members][0][percent]", "30.0"
    assert_includes response.body, "Owner keeps 70%"
  end

  test "users without preview see no share field" do
    get account_sharing_url(@account)

    assert_response :success
    assert_select "input[name*=percent]", count: 0
  end

  test "saving a share stores it for the member" do
    enable_preview

    patch account_sharing_url(@account), params: { sharing: { members: { "0" => member_params(percent: "40") } } }

    assert_equal 40, @account.reload.ownership.percent_for(@member)
    assert_equal 60, @account.ownership.percent_for(@owner)
  end

  test "saving a share on the sharing page also confirms the split for zakat" do
    enable_preview
    assert Zakat::Ownership.new(user: @owner, family: @owner.family).needs_split?(@account)

    patch account_sharing_url(@account), params: { sharing: { members: { "0" => member_params(percent: "40") } } }

    marker = @owner.reload.preferences.dig(Zakat::Ownership::MARKER_KEY, @account.id)
    assert_equal [ @member.id ], marker["member_ids"]
    assert_not Zakat::Ownership.new(user: @owner, family: @owner.family).needs_split?(@account.reload)
  end

  test "a total above 100 saves nothing" do
    enable_preview

    patch account_sharing_url(@account), params: { sharing: { members: { "0" => member_params(percent: "120", permission: "read_only") } } }

    assert_equal 0, @account.account_ownerships.count
    assert_equal "full_control", @account.account_shares.find_by(user: @member).permission
    assert_match "Sharing was not saved", flash[:alert]
  end

  test "unsharing removes the member's share" do
    enable_preview
    @account.ownership.replace!(@member.id => 40)

    patch account_sharing_url(@account), params: { sharing: { members: { "0" => member_params(shared: "0") } } }

    assert_equal 0, @account.account_ownerships.count
    assert_equal 100, @account.reload.ownership.percent_for(@owner)
  end

  test "without preview a submitted share is ignored" do
    patch account_sharing_url(@account), params: { sharing: { members: { "0" => member_params(percent: "40") } } }

    assert_equal 0, @account.account_ownerships.count
  end

  private
    def enable_preview
      @owner.update!(preferences: (@owner.preferences || {}).merge("preview_features_enabled" => true))
    end

    def member_params(shared: "1", permission: "full_control", percent: nil)
      { user_id: @member.id, shared: shared, permission: permission, percent: percent }.compact
    end
end
