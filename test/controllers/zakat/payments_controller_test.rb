require "test_helper"

class Zakat::PaymentsControllerTest < ActionDispatch::IntegrationTest
  include ZakatRulesStandIns
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
    @account = accounts(:depository)
  end

  test "records a payment from an owned account" do
    Zakat::Payments.any_instance.expects(:record!).with(
      account: @account, amount: Money.new(200, @account.currency), date: Date.new(2026, 6, 1)
    )

    post zakat_payments_url, params: { zakat_payment: { account_id: @account.id, amount: "200", date: "2026-06-01" } }

    assert_redirected_to zakat_path
    assert_equal I18n.t("zakat.payments.create.success"), flash[:notice]
  end

  test "rejects an account the user does not own" do
    @account.update!(owner: users(:family_member))
    Zakat::Payments.any_instance.expects(:record!).never

    post zakat_payments_url, params: { zakat_payment: { account_id: @account.id, amount: "200", date: "2026-06-01" } }

    assert_redirected_to zakat_path
    assert_equal I18n.t("zakat.payments.create.invalid"), flash[:alert]
  end

  test "rejects a zero or invalid amount" do
    Zakat::Payments.any_instance.expects(:record!).never

    post zakat_payments_url, params: { zakat_payment: { account_id: @account.id, amount: "0", date: "2026-06-01" } }
    assert_equal I18n.t("zakat.payments.create.invalid"), flash[:alert]

    post zakat_payments_url, params: { zakat_payment: { account_id: @account.id, amount: "abc", date: "2026-06-01" } }
    assert_equal I18n.t("zakat.payments.create.invalid"), flash[:alert]
  end

  test "redirects users without preview access" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    post zakat_payments_url, params: { zakat_payment: { account_id: @account.id, amount: "200", date: "2026-06-01" } }

    assert_redirected_to root_path
  end
end
