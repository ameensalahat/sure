require "test_helper"

class Zakat::PurificationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true, "religion" => "islam"))
    @account = accounts(:depository)
  end

  test "records a purification from an owned account" do
    assert_difference "@account.entries.count", 1 do
      post zakat_purifications_url, params: { zakat_purification: { account_id: @account.id, amount: "300", date: "2026-06-01" } }
    end

    assert_redirected_to zakat_path
    assert_equal I18n.t("zakat.purifications.create.success"), flash[:notice]
    entry = @account.entries.order(:created_at).last
    assert_equal [ 300, Date.new(2026, 6, 1), Zakat::Purifications::CATEGORY_NAME ], [ entry.amount, entry.date, entry.entryable.category.name ]
  end

  test "rejects an account the user does not own" do
    @account.update!(owner: users(:family_member))

    assert_no_difference "Entry.count" do
      post zakat_purifications_url, params: { zakat_purification: { account_id: @account.id, amount: "300", date: "2026-06-01" } }
    end
    assert_equal I18n.t("zakat.purifications.create.invalid"), flash[:alert]
  end

  test "rejects a bad amount or date" do
    assert_no_difference "Entry.count" do
      post zakat_purifications_url, params: { zakat_purification: { account_id: @account.id, amount: "0", date: "2026-06-01" } }
      assert_equal I18n.t("zakat.purifications.create.invalid"), flash[:alert]

      post zakat_purifications_url, params: { zakat_purification: { account_id: @account.id, amount: "abc", date: "2026-06-01" } }
      assert_equal I18n.t("zakat.purifications.create.invalid"), flash[:alert]

      post zakat_purifications_url, params: { zakat_purification: { account_id: @account.id, amount: "5", date: "soon" } }
      assert_equal I18n.t("zakat.purifications.create.invalid"), flash[:alert]
    end
  end

  test "redirects users without preview access" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    assert_no_difference "Entry.count" do
      post zakat_purifications_url, params: { zakat_purification: { account_id: @account.id, amount: "300", date: "2026-06-01" } }
    end
    assert_redirected_to root_path
  end
end
